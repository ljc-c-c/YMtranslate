// Windows system access without native Node modules: one long-lived PowerShell process that
// hosts a small C# helper (SendInput, foreground window, UI Automation text selection).
// Commands go in as JSON lines on stdin; answers come back as JSON lines on stdout.
const { spawn } = require('child_process');
const path = require('path');
const fs = require('fs');
const os = require('os');

const isWin = process.platform === 'win32';


// Only UI Automation still needs PowerShell (COM); everything else goes through win32.js.
// The script loads two .NET assemblies and compiles nothing, so it starts in well under a second.
const LOOP_PS = String.raw`
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::InputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
function Reply($id, $ok, $value) { $o = @{ id = $id; ok = $ok; value = $value }; [Console]::Out.WriteLine(($o | ConvertTo-Json -Compress -Depth 4)); [Console]::Out.Flush() }
function UiaSelection() {
  try {
    $el = [System.Windows.Automation.AutomationElement]::FocusedElement
    if ($el -eq $null) { return '' }
    $p = $null
    if ($el.TryGetCurrentPattern([System.Windows.Automation.TextPattern]::Pattern, [ref]$p)) {
      $s = ''
      foreach ($r in $p.GetSelection()) { $s += $r.GetText(-1) }
      return $s
    }
  } catch {}
  return ''
}
[Console]::Out.WriteLine('{"ready":true}'); [Console]::Out.Flush()
while ($true) {
  $line = [Console]::In.ReadLine()
  if ($line -eq $null) { break }
  try {
    $cmd = $line | ConvertFrom-Json
    switch ($cmd.op) {
      'uiaSelection' { Reply $cmd.id $true (UiaSelection) }
      'ping' { Reply $cmd.id $true 'pong' }
      default { Reply $cmd.id $false ('unknown op ' + $cmd.op) }
    }
  } catch { Reply $cmd.id $false $_.Exception.Message }
}
`;

const IDLE_STOP_MS = 2 * 60 * 1000;
const win32 = require('./win32');

class NativeHelper {
  constructor() {
    this.proc = null;
    this.seq = 0;
    this.pending = new Map();
    this.buffer = '';
    this.ready = null;
  }

  start() {
    if (!isWin || this.proc) return this.ready;
    const script = writeScript('ymtranslate-helper.ps1', LOOP_PS);
    const proc = spawn('powershell.exe', ['-NoProfile', '-NoLogo', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', script], {
      windowsHide: true,
    });
    this.proc = proc;
    this.buffer = '';
    this.ready = Promise.race([new Promise((resolve) => { this.onReady = resolve; }), new Promise((resolve) => setTimeout(resolve, 10000))]);
    proc.stdout.setEncoding('utf8');
    proc.stdout.on('data', (chunk) => { if (this.proc === proc) this.onData(chunk); });
    proc.stderr.on('data', () => {});
    // Without these, a blocked PowerShell or a write after it died throws from an event and
    // takes the whole app down.
    proc.on('error', () => this.exited(proc));
    proc.stdin.on('error', () => {});
    // An old process stopped for idling exits later: it must not drop the one started since.
    proc.on('exit', () => this.exited(proc));
    return this.ready;
  }

  exited(proc) {
    if (this.proc !== proc) return;
    this.proc = null;
    this.onReady?.();
    for (const { reject } of this.pending.values()) reject(new Error('helper exited'));
    this.pending.clear();
  }

  onData(chunk) {
    this.buffer += chunk;
    let idx;
    while ((idx = this.buffer.indexOf('\n')) >= 0) {
      const line = this.buffer.slice(0, idx).trim();
      this.buffer = this.buffer.slice(idx + 1);
      if (!line.startsWith('{')) continue;
      let msg;
      try { msg = JSON.parse(line); } catch { continue; }
      if (msg.ready) { this.onReady?.(); continue; }
      const p = this.pending.get(msg.id);
      if (!p) continue;
      this.pending.delete(msg.id);
      if (msg.ok) p.resolve(msg.value); else p.reject(new Error(msg.value));
    }
  }

  async call(op, args = {}, timeout = 3000) {
    if (!isWin) return null;
    // Direct Win32 first; the PowerShell process is only for UI Automation (or if koffi failed).
    const direct = win32.load();
    if (direct && op !== 'uiaSelection') {
      try {
        if (op === 'focus') return direct.focus(args.hwnd);
        if (op === 'foreground') { const f = direct.foreground(); return [f.exe, f.name, f.title, f.hwnd].join('\u001f'); }
        if (direct[op]) return direct[op]();
      } catch { /* fall through to the helper */ }
    }
    clearTimeout(this.idleTimer);
    this.idleTimer = setTimeout(() => this.stop(), IDLE_STOP_MS);
    await this.start();
    const proc = this.proc;
    if (!proc) throw new Error('helper unavailable');
    const id = ++this.seq;
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => { this.pending.delete(id); reject(new Error(`${op} timeout`)); }, timeout);
      this.pending.set(id, { resolve: (v) => { clearTimeout(timer); resolve(v); }, reject: (e) => { clearTimeout(timer); reject(e); } });
      proc.stdin.write(`${JSON.stringify({ id, op, ...args })}\n`);
    });
  }

  async foreground() {
    try {
      const raw = await this.call('foreground');
      const [exe, name, title, hwnd] = String(raw || '').split('\u001f');
      return { exe, name: name || exe, title, hwnd };
    } catch {
      return { exe: '', name: '', title: '', hwnd: '' };
    }
  }

  stop() {
    clearTimeout(this.idleTimer);
    const proc = this.proc;
    if (!proc) return;
    this.exited(proc);
    try { proc.stdin.end(); proc.kill(); } catch {}
  }
}

// The scripts never change while the app runs: write each once, not on every call.
const written = new Set();
function writeScript(name, body) {
  const file = path.join(os.tmpdir(), name);
  if (!written.has(name) || !fs.existsSync(file)) {
    fs.writeFileSync(file, `\ufeff${body}`, 'utf8');
    written.add(name);
  }
  return file;
}

const helper = new NativeHelper();

module.exports = { helper, isWin };
