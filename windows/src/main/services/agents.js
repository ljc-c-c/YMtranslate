// Translation through the user's local agent CLIs: Claude Code, Codex (local CLI or the
// managed component with ChatGPT sign-in) and GitHub Copilot. Same flags and event parsing as
// ClaudeCodeRunner / CodexCLIRunner / GitHubCopilotRunner on the Mac: no tools, no MCP,
// no settings files, read-only sandbox, and the text goes in on stdin where the CLI allows.
const { spawn, execFile } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { QueryError } = require('./http');
const L = require('../../shared/languages');

const isWin = process.platform === 'win32';
let dataDir = os.tmpdir();
function init(dir) { dataDir = dir; }

// ------------------------------------------------------------------ binary discovery
const pathCache = {};
function candidates(name) {
  const home = os.homedir();
  const appData = process.env.APPDATA || path.join(home, 'AppData', 'Roaming');
  const local = process.env.LOCALAPPDATA || path.join(home, 'AppData', 'Local');
  if (isWin) {
    return [
      path.join(home, '.local', 'bin', `${name}.exe`),
      path.join(appData, 'npm', `${name}.cmd`),
      path.join(local, 'Programs', name, `${name}.exe`),
      path.join(local, 'Microsoft', 'WinGet', 'Links', `${name}.exe`),
      path.join(home, 'scoop', 'shims', `${name}.exe`),
    ];
  }
  return [path.join(home, '.local', 'bin', name), `/opt/homebrew/bin/${name}`, `/usr/local/bin/${name}`, path.join(home, '.npm-global', 'bin', name)];
}

function which(name) {
  return new Promise((resolve) => {
    execFile(isWin ? 'where.exe' : '/usr/bin/which', [name], { windowsHide: true, timeout: 5000 }, (err, out) => {
      if (err) return resolve(null);
      const lines = String(out).split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
      resolve(lines.find((l) => /\.(exe|cmd)$/i.test(l)) || lines[0] || null);
    });
  });
}

async function findBinary(name, configured) {
  if (configured && fs.existsSync(configured)) return configured;
  if (pathCache[name] && fs.existsSync(pathCache[name])) return pathCache[name];
  const found = (await which(name)) || candidates(name).find((p) => fs.existsSync(p));
  if (found) pathCache[name] = found;
  return found || null;
}

// cmd.exe quoting for .cmd shims (npm installs): quote, double inner quotes, ^-escape metacharacters.
function cmdArg(a) {
  const s = String(a);
  if (s === '') return '""';
  return `"${s.replace(/"/g, '""')}"`.replace(/([&|<>^%!])/g, '^$1');
}

// On Windows a .cmd CLI runs as cmd.exe -> node -> ...: killing cmd.exe alone left the real
// CLI running (and spending tokens) after a cancel or timeout. Kill the whole tree.
function killTree(child) {
  if (!child.pid || child.exitCode != null) return;
  if (isWin) {
    spawn('taskkill', ['/pid', String(child.pid), '/T', '/F'], { windowsHide: true, stdio: 'ignore' }).on('error', () => child.kill());
  } else child.kill();
}

function run(binary, args, { stdin, env, onLine, signal, timeout = 180000, cwd } = {}) {
  return new Promise((resolve, reject) => {
    const viaCmd = isWin && /\.(cmd|bat)$/i.test(binary);
    const child = viaCmd
      ? spawn(process.env.ComSpec || 'cmd.exe', ['/d', '/s', '/c', `"${[cmdArg(binary), ...args.map(cmdArg)].join(' ')}"`], { env, cwd, windowsHide: true, windowsVerbatimArguments: true })
      : spawn(binary, args, { env, cwd, windowsHide: true });
    let buffer = '';
    let stderr = '';
    const timer = setTimeout(() => { killTree(child); reject(new QueryError('timeout', '请求超时')); }, timeout);
    const abort = () => { killTree(child); reject(new QueryError('cancelled', '已取消')); };
    if (signal?.aborted) abort();
    else signal?.addEventListener('abort', abort, { once: true });
    // Writing the prompt to a CLI that already exited raises EPIPE as an event.
    child.stdin.on('error', () => {});
    child.stdout.setEncoding('utf8');
    child.stdout.on('data', (chunk) => {
      buffer += chunk;
      let i;
      while ((i = buffer.indexOf('\n')) >= 0) {
        const line = buffer.slice(0, i).trim();
        buffer = buffer.slice(i + 1);
        if (line) onLine?.(line);
      }
    });
    child.stderr.on('data', (c) => { stderr += c; if (stderr.length > 20000) stderr = stderr.slice(-20000); });
    child.on('error', (e) => { clearTimeout(timer); signal?.removeEventListener('abort', abort); reject(new QueryError('api', e.message)); });
    child.on('close', (code) => {
      clearTimeout(timer);
      signal?.removeEventListener('abort', abort);
      if (buffer.trim()) onLine?.(buffer.trim());
      resolve({ code, stderr });
    });
    if (stdin != null) child.stdin.end(stdin, 'utf8');
    else child.stdin.end();
  });
}

function prompts(store, text, from, to) {
  const { activePrompt } = require('./ai');
  const mode = activePrompt(store, 'translation');
  const toName = L.byId[to]?.en || to;
  const fromName = from === 'auto' ? 'the detected language' : L.byId[from]?.en || from;
  const user = (mode.userPrompt || '').trim()
    ? mode.userPrompt.replace(/\$?\{\{?queryText\}?\}/g, text).replace(/\$?\{\{?queryTargetLanguage\}?\}/g, toName).replace(/\$?\{\{?queryFromLanguage\}?\}/g, fromName)
    : `Translate the following ${fromName} text into ${toName}. Output only the translation.\n\n${text}`;
  return { system: mode.systemPrompt, user, promptMode: mode.id };
}

function parseJSON(line) {
  try { return JSON.parse(line); } catch { return null; }
}

// ------------------------------------------------------------------ Claude Code
const EFFORT_FIELD = (opts) => ({ key: 'effort', type: 'select', titleKey: 'service.claude_code.effort.title', options: opts, default: '' });
const BINARY_FIELD = (placeholder) => ({ key: 'binaryPath', type: 'text', titleText: '可执行文件路径（可选）', placeholder });

const claudeCode = {
  id: 'ClaudeCode', titleKey: 'service.claude_code.name', icon: 'ClaudeCode', needsKey: false, isAI: true, isAgent: true,
  riskKey: 'service.claude_code.risk_warning',
  config: [
    { key: 'model', type: 'model', titleKey: 'service.configuration.openai.model.title', options: ['sonnet', 'opus', 'haiku'] },
    EFFORT_FIELD([['', 'service.claude_code.effort.default'], ['low', 'service.claude_code.effort.low'], ['medium', 'service.claude_code.effort.medium'], ['high', 'service.claude_code.effort.high'], ['xhigh', 'service.claude_code.effort.xhigh'], ['max', 'service.claude_code.effort.max']]),
    BINARY_FIELD(isWin ? '%USERPROFILE%\\.local\\bin\\claude.exe' : '~/.local/bin/claude'),
  ],
  modelName: (s) => s.model || 'sonnet',
  modelList: () => ['sonnet', 'opus', 'haiku'],
  async translate({ text, from, to, signal, onStream, settings, store }) {
    const bin = await findBinary('claude', settings.binaryPath);
    if (!bin) throw new QueryError('noKey', '未检测到 Claude Code，请先安装');
    const { system, user, promptMode } = prompts(store, text, from, to);
    const args = ['-p', '--print', '--verbose', '--output-format', 'stream-json', '--include-partial-messages', '--no-session-persistence', '--tools', '', '--strict-mcp-config', '--setting-sources', ''];
    if (settings.model) args.push('--model', settings.model);
    if (settings.effort) args.push('--effort', settings.effort);
    args.push('--system-prompt', system);
    let full = '';
    let final = '';
    let error = '';
    const { code, stderr } = await run(bin, args, {
      stdin: user, signal, cwd: os.tmpdir(),
      onLine: (line) => {
        const j = parseJSON(line);
        if (!j) return;
        if (j.type === 'stream_event' && j.event?.type === 'content_block_delta' && j.event.delta?.type === 'text_delta') {
          full += j.event.delta.text;
          onStream?.(full);
        } else if (j.type === 'assistant' && !full) {
          const t = (j.message?.content || []).filter((c) => c.type === 'text').map((c) => c.text).join('');
          if (t) { final = t; onStream?.(t); }
        } else if (j.type === 'result') {
          if (j.is_error) error = j.result || 'Claude Code error';
          else if (j.result) final = j.result;
        }
      },
    });
    if (error) throw new QueryError('api', /login|auth/i.test(error) ? 'Claude Code 未登录，请运行 `claude` 完成登录' : error);
    const out = (final || full).trim();
    if (!out) throw new QueryError('api', `CLI 错误：${(stderr || '').trim().split('\n').pop() || `退出码 ${code}`}`);
    return { translation: out, model: settings.model || 'sonnet', promptMode, promptScope: 'translation' };
  },
};

// ------------------------------------------------------------------ Codex
const CODEX_DISABLED = ['shell_tool', 'shell_snapshot', 'browser_use', 'browser_use_external', 'in_app_browser', 'computer_use', 'image_generation', 'apps'];
const CODEX_RELEASE = '0.153.4';
const CODEX_PACKAGES = {
  x64: { file: 'codex-x86_64-pc-windows-msvc.exe.zip', exe: 'codex-x86_64-pc-windows-msvc.exe', sha256: 'c016b0e6968b78586919c720d2685a03712f6d5f11bcd9d6f92c91eb8c41ba16', size: 104174469 },
  arm64: { file: 'codex-aarch64-pc-windows-msvc.exe.zip', exe: 'codex-aarch64-pc-windows-msvc.exe', sha256: 'a9984f916e3753ac1debbaccc1117c1e98602b85eec5c95aff7278bddd79a6b7', size: 95966092 },
};

const codexManaged = {
  dir: () => path.join(dataDir, 'codex'),
  home: () => path.join(dataDir, 'codex-home'),
  binary() { return path.join(this.dir(), isWin ? 'codex.exe' : 'codex'); },
  installed() { return fs.existsSync(this.binary()); },
  progress: null,
  loginProcess: null,
  loginURL: '',
  async install(onChange) {
    if (!isWin) throw new Error('托管组件仅提供 Windows 版本');
    const pkg = CODEX_PACKAGES[process.arch === 'arm64' ? 'arm64' : 'x64'];
    const zipPath = path.join(this.dir(), pkg.file);
    this.progress = 0;
    onChange?.();
    try {
      await require('../downloads').downloadAll('codex', [{ url: `https://github.com/openai/codex/releases/download/rust-v${CODEX_RELEASE}/${pkg.file}`, dest: zipPath, sha256: pkg.sha256, size: pkg.size }], (p) => { this.progress = p; onChange?.(); });
      const AdmZip = require('adm-zip');
      const zip = new AdmZip(zipPath);
      const entry = zip.getEntries().find((e) => e.entryName.endsWith('.exe'));
      if (!entry) throw new Error('Codex 组件校验失败，请重新下载。');
      fs.writeFileSync(this.binary(), entry.getData());
      fs.rmSync(zipPath, { force: true });
    } finally {
      this.progress = null;
      onChange?.();
    }
  },
  env() {
    fs.mkdirSync(this.home(), { recursive: true });
    return { ...process.env, CODEX_HOME: this.home() };
  },
  async status() {
    if (!this.installed()) return { installed: false, loggedIn: false };
    const { code } = await run(this.binary(), ['login', 'status'], { env: this.env(), timeout: 20000 }).catch(() => ({ code: 1 }));
    return { installed: true, loggedIn: code === 0, authorizing: Boolean(this.loginProcess), loginURL: this.loginURL };
  },
  login(onChange, openURL) {
    if (this.loginProcess) { if (this.loginURL) openURL(this.loginURL); return; }
    const child = spawn(this.binary(), ['login'], { env: this.env(), windowsHide: true });
    this.loginProcess = child;
    const scan = (chunk) => {
      const m = String(chunk).match(/https:\/\/auth\.openai\.com\/\S+/);
      if (m && !this.loginURL) { this.loginURL = m[0]; openURL(this.loginURL); onChange?.(); }
    };
    child.stdout.on('data', scan);
    child.stderr.on('data', scan);
    // Quitting mid-sign-in must not leave `codex login` (and its local callback server) behind.
    const onQuit = () => { try { child.kill(); } catch {} }; // exit handlers can't wait for taskkill
    process.once('exit', onQuit);
    const ended = () => {
      process.removeListener('exit', onQuit);
      if (this.loginProcess !== child) return;
      this.loginProcess = null; this.loginURL = ''; onChange?.();
    };
    child.on('error', ended);
    child.on('close', ended);
    onChange?.();
  },
  cancelLogin() { if (this.loginProcess) killTree(this.loginProcess); },
  async logout() { if (this.installed()) await run(this.binary(), ['logout'], { env: this.env(), timeout: 20000 }).catch(() => {}); },
};

const codex = {
  id: 'CodexCLI', titleKey: 'service.codex_cli.name', icon: 'CodexCLI', needsKey: false, isAI: true, isAgent: true,
  riskKey: 'service.codex_cli.enable_risk_alert.message',
  config: [
    { key: 'accessMode', type: 'select', titleText: '使用方式', options: [['localCLI', '本机 Codex CLI'], ['managed', 'service.codex_cli.managed.login']], default: 'localCLI' },
    { key: 'codexAccount', type: 'codexAccount' },
    { key: 'model', type: 'model', titleKey: 'service.configuration.openai.model.title', options: [] },
    EFFORT_FIELD([['', 'service.codex_cli.managed.reasoning_default'], ['minimal', 'minimal'], ['low', 'low'], ['medium', 'medium'], ['high', 'high'], ['xhigh', 'xhigh']]),
    BINARY_FIELD(isWin ? '%APPDATA%\\npm\\codex.cmd' : '/opt/homebrew/bin/codex'),
  ],
  modelName: (s) => s.model || '',
  modelList: () => [],
  managed: codexManaged,
  async translate({ text, from, to, signal, onStream, settings, store }) {
    const managed = settings.accessMode === 'managed';
    let bin;
    let env = process.env;
    if (managed) {
      if (!codexManaged.installed()) throw new QueryError('noKey', 'Codex 组件不可用，请在 Codex 设置中下载。');
      bin = codexManaged.binary();
      env = codexManaged.env();
    } else {
      bin = await findBinary('codex', settings.binaryPath);
      if (!bin) throw new QueryError('noKey', '未检测到 Codex CLI，请先安装，或在设置中改用 ChatGPT 登录');
    }
    const { system, user, promptMode } = prompts(store, text, from, to);
    const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ym-codex-'));
    const args = ['exec', '--json', '--skip-git-repo-check', '--ephemeral', '--sandbox', 'read-only', '-C', work];
    for (const f of CODEX_DISABLED) args.push('--disable', f);
    if (settings.model) args.push('-m', settings.model);
    if (settings.effort) args.push('-c', `model_reasoning_effort=${settings.effort}`);
    args.push('--', '-');
    let message = '';
    let error = '';
    try {
      const { code, stderr } = await run(bin, args, {
        stdin: `${system}\n\n${user}`, env, signal, cwd: work,
        onLine: (line) => {
          const j = parseJSON(line);
          if (!j) return;
          if (j.type === 'item.completed' && j.item?.type === 'agent_message' && j.item.text) { message = j.item.text; onStream?.(message); }
          else if (j.type === 'item.completed' && j.item?.type === 'error') error = j.item.message || 'Codex error';
          else if (j.type === 'error' || j.type === 'turn.failed') error = j.message || j.error?.message || 'Codex error';
        },
      });
      if (!message) {
        const tail = error || (stderr || '').trim().split('\n').pop() || `退出码 ${code}`;
        throw new QueryError('api', /login|auth|401/i.test(tail) ? (managed ? '请前往“设置 → 服务 → Codex”，登录 ChatGPT 后重试。' : 'Codex 未登录，请运行 `codex login`') : `CLI 错误：${tail}`);
      }
    } finally {
      fs.rm(work, { recursive: true, force: true }, () => {});
    }
    return { translation: message.trim(), model: settings.model || 'Codex', promptMode, promptScope: 'translation' };
  },
};

// ------------------------------------------------------------------ GitHub Copilot
const copilot = {
  id: 'GitHubCopilot', titleKey: 'service.github_copilot.name', icon: 'GitHubCopilot', needsKey: false, isAI: true, isAgent: true,
  config: [
    { key: 'model', type: 'model', titleKey: 'service.configuration.openai.model.title', options: ['claude-sonnet-5-5', 'gpt-6-luna', 'gemini-pro-latest'] },
    EFFORT_FIELD([['', 'service.claude_code.effort.default'], ['low', 'service.claude_code.effort.low'], ['medium', 'service.claude_code.effort.medium'], ['high', 'service.claude_code.effort.high']]),
    BINARY_FIELD(isWin ? '%APPDATA%\\npm\\copilot.cmd' : '/opt/homebrew/bin/copilot'),
  ],
  modelName: (s) => s.model || '',
  modelList: () => ['claude-sonnet-5-5', 'gpt-6-luna', 'gemini-pro-latest'],
  async translate({ text, from, to, signal, onStream, settings, store }) {
    const bin = await findBinary('copilot', settings.binaryPath);
    if (!bin) throw new QueryError('noKey', '未检测到 GitHub Copilot CLI，请先安装（npm install -g @github/copilot）');
    const { system, user, promptMode } = prompts(store, text, from, to);
    const logDir = path.join(dataDir, 'copilot-logs');
    fs.mkdirSync(logDir, { recursive: true });
    const args = ['-p', `${system}\n\n${user}`, '--output-format', 'json', '--no-color', '--log-dir', logDir];
    if (settings.model) args.push('--model', settings.model);
    if (settings.effort) args.push('--reasoning-effort', settings.effort);
    args.push('--available-tools', '__easydict_tools_disabled__');
    let full = '';
    let final = '';
    const { code, stderr } = await run(bin, args, {
      signal, cwd: os.tmpdir(),
      onLine: (line) => {
        const j = parseJSON(line);
        if (!j) return;
        if (j.type === 'assistant.message_delta' && j.data?.deltaContent) { full += j.data.deltaContent; onStream?.(full); }
        else if (j.type === 'assistant.message' && j.data?.content) final = j.data.content;
      },
    });
    const out = (full || final).trim();
    if (!out) throw new QueryError('api', `CLI 错误：${(stderr || '').trim().split('\n').pop() || `退出码 ${code}`}`);
    return { translation: out, model: settings.model || 'Copilot', promptMode, promptScope: 'translation' };
  },
};

module.exports = { init, services: [claudeCode, codex, copilot], codexManaged, findBinary, cmdArg };
