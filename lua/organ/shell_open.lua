-- Open a file or URL with its default Windows handler through ShellExecuteW,
-- which is what `start` calls, without a command interpreter: the target
-- reaches the handler as one string, so `&`, `|`, `^`, `%VAR%` and quotes
-- in it are never parsed as commands.

local M = {}

local ffi = require("ffi")

-- Each declaration on its own: one another plugin already made must not
-- keep the others from being declared.
for _, decl in ipairs({
  "int MultiByteToWideChar(unsigned int cp, unsigned long flags, const char *s, int n, wchar_t *w, int wn);",
  "long CoInitializeEx(void *reserved, unsigned long coinit);",
  "void *ShellExecuteW(void *hwnd, const wchar_t *op, const wchar_t *file, const wchar_t *params, const wchar_t *dir, int show);",
}) do
  pcall(ffi.cdef, decl)
end

local CP_UTF8 = 65001
local COINIT_APARTMENTTHREADED = 0x2
local COINIT_DISABLE_OLE1DDE = 0x4
local SW_SHOWNORMAL = 1

local shell32
local com_ready = false

local function wide(s)
  local n = ffi.C.MultiByteToWideChar(CP_UTF8, 0, s, #s, nil, 0)
  if n == 0 then
    return nil
  end
  local buf = ffi.new("wchar_t[?]", n + 1)
  ffi.C.MultiByteToWideChar(CP_UTF8, 0, s, #s, buf, n)
  buf[n] = 0
  return buf
end

-- Returns true, or false and a message.
function M.open(target)
  if type(target) ~= "string" or target == "" or target:find("%z") then
    return false, "nothing to open"
  end
  if not shell32 then
    local ok, lib = pcall(ffi.load, "shell32")
    if not ok then
      return false, "shell32 not available: " .. tostring(lib)
    end
    shell32 = lib
  end
  if not com_ready then
    -- ShellExecute may hand the target to a shell extension, which needs
    -- COM on the calling thread.
    pcall(function()
      ffi.load("ole32").CoInitializeEx(nil, COINIT_APARTMENTTHREADED + COINIT_DISABLE_OLE1DDE)
    end)
    com_ready = true
  end
  local file = wide(target)
  if not file then
    return false, "target is not valid UTF-8"
  end
  local r = shell32.ShellExecuteW(nil, wide("open"), file, nil, nil, SW_SHOWNORMAL)
  local code = tonumber(ffi.cast("intptr_t", r))
  if code <= 32 then
    return false, "ShellExecute failed (" .. code .. ")"
  end
  return true
end

return M
