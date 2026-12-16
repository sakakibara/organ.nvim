-- Open a file or URL with its default Windows handler through
-- ShellExecuteExW, without a command interpreter, so `&`, `|`, `^` and
-- `%VAR%` in the target are never parsed as commands.  The call runs on a
-- worker thread with Windows' own error dialogs off, so a slow or failing
-- handler never blocks the editor.

local M = {}

-- Runs on the worker thread: a fresh Lua state, so no upvalues.
local function worker(target, done)
  local ffi = require("ffi")
  pcall(
    ffi.cdef,
    [[
typedef struct {
  uint32_t cbSize;
  uint32_t fMask;
  void *hwnd;
  const uint16_t *lpVerb;
  const uint16_t *lpFile;
  const uint16_t *lpParameters;
  const uint16_t *lpDirectory;
  int nShow;
  void *hInstApp;
  void *lpIDList;
  const uint16_t *lpClass;
  void *hkeyClass;
  uint32_t dwHotKey;
  void *hIconOrMonitor;
  void *hProcess;
} organ_shellexecuteinfo;
int organ_MultiByteToWideChar(unsigned int cp, uint32_t flags, const char *s, int n, uint16_t *w, int wn) __asm__("MultiByteToWideChar");
uint32_t organ_GetLastError(void) __asm__("GetLastError");
int32_t organ_CoInitializeEx(void *reserved, uint32_t coinit) __asm__("CoInitializeEx");
void organ_CoUninitialize(void) __asm__("CoUninitialize");
int organ_ShellExecuteExW(organ_shellexecuteinfo *info) __asm__("ShellExecuteExW");
]]
  )
  local CP_UTF8, MB_ERR_INVALID_CHARS = 65001, 0x8
  local COINIT_APARTMENTTHREADED, COINIT_DISABLE_OLE1DDE = 0x2, 0x4
  local SEE_MASK_NOASYNC, SEE_MASK_FLAG_NO_UI = 0x100, 0x400
  local SW_SHOWNORMAL = 1
  local function wide(s)
    local n = ffi.C.organ_MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, #s, nil, 0)
    if n == 0 then
      return nil
    end
    local buf = ffi.new("uint16_t[?]", n + 1)
    ffi.C.organ_MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, #s, buf, n)
    buf[n] = 0
    return buf
  end
  local ok, err = pcall(function()
    local file = wide(target)
    if not file then
      error("not valid UTF-8", 0)
    end
    local verb = wide("open")
    local shell32 = ffi.load("shell32")
    local ole32 = ffi.load("ole32")
    local hr = ole32.organ_CoInitializeEx(nil, COINIT_APARTMENTTHREADED + COINIT_DISABLE_OLE1DDE)
    local info = ffi.new("organ_shellexecuteinfo")
    info.cbSize = ffi.sizeof(info)
    info.fMask = SEE_MASK_FLAG_NO_UI + SEE_MASK_NOASYNC
    info.lpVerb = verb
    info.lpFile = file
    info.nShow = SW_SHOWNORMAL
    local launched = shell32.organ_ShellExecuteExW(info) ~= 0
    local code = launched and 0 or ffi.C.organ_GetLastError()
    if hr >= 0 then
      ole32.organ_CoUninitialize()
    end
    if not launched then
      error("Windows error " .. tostring(code), 0)
    end
  end)
  done:send(ok, not ok and tostring(err) or nil)
end

-- In a URL a quote, a space or a control character would let the
-- handler's command line split the target; a valid URL holds none of them
-- unencoded.
function M.encode_url(url)
  return (url:gsub('[%c "]', function(c)
    return string.format("%%%02X", c:byte())
  end))
end

-- Opens `target` and later calls `on_done(ok, err)` on the main loop.
function M.open(target, on_done)
  on_done = on_done or function() end
  if type(target) ~= "string" or target == "" or target:find("%z") then
    on_done(false, "nothing to open")
    return
  end
  local done
  done = vim.uv.new_async(function(ok, err)
    done:close()
    vim.schedule(function()
      on_done(ok, err)
    end)
  end)
  vim.uv.new_thread(worker, target, done)
end

return M
