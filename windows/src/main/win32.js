// Direct Win32 calls through koffi (FFI), so simulated keys, the clipboard sequence number and
// the foreground window need no helper process. Returns null on other platforms or if koffi
// cannot load, and callers fall back to the PowerShell helper.
const path = require('path');

let api;

function load() {
  if (api !== undefined) return api;
  api = null;
  if (process.platform !== 'win32') return api;
  try {
    const koffi = require('koffi');
    const user32 = koffi.load('user32.dll');
    const kernel32 = koffi.load('kernel32.dll');
    const fn = {
      keybd_event: user32.func('void __stdcall keybd_event(uint8_t bVk, uint8_t bScan, uint32_t dwFlags, uintptr_t dwExtraInfo)'),
      GetAsyncKeyState: user32.func('int16_t __stdcall GetAsyncKeyState(int vKey)'),
      GetClipboardSequenceNumber: user32.func('uint32_t __stdcall GetClipboardSequenceNumber()'),
      GetForegroundWindow: user32.func('intptr_t __stdcall GetForegroundWindow()'),
      SetForegroundWindow: user32.func('bool __stdcall SetForegroundWindow(intptr_t hWnd)'),
      IsIconic: user32.func('bool __stdcall IsIconic(intptr_t hWnd)'),
      ShowWindow: user32.func('bool __stdcall ShowWindow(intptr_t hWnd, int nCmdShow)'),
      GetWindowThreadProcessId: user32.func('uint32_t __stdcall GetWindowThreadProcessId(intptr_t hWnd, _Out_ uint32_t *lpdwProcessId)'),
      GetWindowTextW: user32.func('int __stdcall GetWindowTextW(intptr_t hWnd, uint16_t *lpString, int nMaxCount)'),
      OpenProcess: kernel32.func('intptr_t __stdcall OpenProcess(uint32_t dwDesiredAccess, bool bInheritHandle, uint32_t dwProcessId)'),
      QueryFullProcessImageNameW: kernel32.func('bool __stdcall QueryFullProcessImageNameW(intptr_t hProcess, uint32_t dwFlags, uint16_t *lpExeName, _Inout_ uint32_t *lpdwSize)'),
      CloseHandle: kernel32.func('bool __stdcall CloseHandle(intptr_t hObject)'),
      K32EmptyWorkingSet: kernel32.func('bool __stdcall K32EmptyWorkingSet(intptr_t hProcess)'),
    };
    const u16 = (arr, n) => Buffer.from(arr.buffer, arr.byteOffset, n * 2).toString('utf16le');
    const KEYUP = 0x0002;
    const MODIFIERS = [0x10, 0x11, 0x12, 0x5b, 0x5c, 0xa0, 0xa1, 0xa2, 0xa3, 0xa4, 0xa5];

    const releaseModifiers = () => {
      for (const vk of MODIFIERS) if (fn.GetAsyncKeyState(vk) & 0x8000) fn.keybd_event(vk, 0, KEYUP, 0);
    };
    const chord = (mod, vk) => {
      releaseModifiers();
      fn.keybd_event(mod, 0, 0, 0);
      fn.keybd_event(vk, 0, 0, 0);
      fn.keybd_event(vk, 0, KEYUP, 0);
      fn.keybd_event(mod, 0, KEYUP, 0);
    };

    api = {
      copy: () => chord(0x11, 0x43),
      paste: () => chord(0x11, 0x56),
      selectAll: () => chord(0x11, 0x41),
      clipSeq: () => fn.GetClipboardSequenceNumber(),
      foreground() {
        const hwnd = fn.GetForegroundWindow();
        const pid = [0];
        fn.GetWindowThreadProcessId(hwnd, pid);
        const title = new Uint16Array(512);
        const tn = fn.GetWindowTextW(hwnd, title, 512);
        let exe = '';
        const h = fn.OpenProcess(0x1000, false, pid[0]); // PROCESS_QUERY_LIMITED_INFORMATION
        if (h) {
          const buf = new Uint16Array(1024);
          const size = [1024];
          if (fn.QueryFullProcessImageNameW(h, 0, buf, size)) exe = path.win32.basename(u16(buf, size[0]), '.exe');
          fn.CloseHandle(h);
        }
        return { exe, name: exe, title: tn > 0 ? u16(title, tn) : '', hwnd: String(hwnd) };
      },
      // Moves a process's resident pages to the standby list; they come back on use. Task Manager
      // counts the private working set, so idle processes stop showing memory they do not touch.
      trim(pid) {
        const h = fn.OpenProcess(0x1000 | 0x0100, false, pid); // QUERY_LIMITED_INFORMATION | SET_QUOTA
        if (!h) return false;
        try { return fn.K32EmptyWorkingSet(h); } finally { fn.CloseHandle(h); }
      },
      focus(hwnd) {
        const h = Number(hwnd);
        if (!h) return;
        // A background process may not take the foreground; a synthetic Alt tap lifts the lock.
        fn.keybd_event(0x12, 0, 0, 0);
        fn.keybd_event(0x12, 0, KEYUP, 0);
        if (fn.IsIconic(h)) fn.ShowWindow(h, 9); // SW_RESTORE
        fn.SetForegroundWindow(h);
      },
    };
  } catch {
    api = null;
  }
  return api;
}

module.exports = { load };
