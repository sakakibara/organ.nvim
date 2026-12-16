-- Opening an image or URL in the system handler must not let cmd.exe run
-- part of the target: `&` in a file name or URL is text.
-- Run via: nvim --headless -l tests/open_no_shell_test.lua

local root = vim.fn.getcwd()
dofile(root .. "/tests/_bootstrap.lua")

local compat = require("organ.compat")
local link = require("organ.link")

local function eq(got, want, what)
  assert(got == want, what .. ": got " .. vim.inspect(got) .. ", want " .. vim.inspect(want))
end

eq(link.encode_url('https://h/?a= 1"&b\t'), "https://h/?a=%201%22&b%09", "encode_url")
eq(
  link.encode_url("https://h/a%20b?x=1&y=2#f"),
  "https://h/a%20b?x=1&y=2#f",
  "encode_url keeps a URL"
)
eq(
  link.encode_url("https://h/<{|}>^`\\"),
  "https://h/%3C%7B%7C%7D%3E%5E%60%5C",
  "encode_url unsafe"
)
eq(compat.cmd_escape("https://h/?a=1&b=2|c"), "https://h/?a=1^&b=2^|c", "cmd_escape")
eq(compat.cmd_escape("C:/a b/x&y.png"), "C:/a b/x&y.png", "cmd_escape leaves quoted targets")

if vim.fn.has("win32") ~= 1 then
  print("open without shell: Windows part skipped")
  return
end

local dir = vim.fn.tempname()
vim.fn.mkdir(dir, "p")
vim.fn.chdir(dir)

local function marker_exists(name)
  for entry, kind in vim.fs.dir(dir) do
    if kind == "directory" and entry:find(name, 1, true) then
      return true
    end
  end
  return false
end

local function wait_marker(name)
  vim.wait(3000, function()
    return marker_exists(name)
  end)
  return marker_exists(name)
end

-- The check can see a command that ran in this directory.
vim.system({ "cmd.exe", "/c", "mkdir", "control" }, { cwd = dir }):wait()
assert(wait_marker("control"), "control marker not seen")

local failures = {}
local function launched(obj, what)
  if not obj then
    failures[#failures + 1] = what .. ": not opened"
    return
  end
  local r = obj:wait(10000)
  if r.code ~= 0 then
    failures[#failures + 1] = what .. ": opener exited " .. tostring(r.code)
  end
end

local file = dir .. "/a&mkdir,pwned1&b.txt"
vim.fn.writefile({ "x" }, file)
launched(require("organ.image")._open_in_system(file), "image open")

local opened = {}
local real = compat.ui_open
compat.ui_open = function(target)
  local obj, err = real(target)
  opened[#opened + 1] = obj or false
  return obj, err
end
link.dispatch({ kind = "url", url = "https://example.invalid/?a=1&mkdir,pwned2&b=2" })
link.dispatch({ kind = "url", url = 'https://example.invalid/?a= 1"&mkdir pwned3&"' })
compat.ui_open = real
for i, obj in ipairs(opened) do
  launched(obj or nil, "url open " .. i)
end

for _, name in ipairs({ "pwned1", "pwned2", "pwned3" }) do
  if wait_marker(name) then
    failures[#failures + 1] = name .. " exists: a command ran"
  end
end

assert(#failures == 0, table.concat(failures, "; "))
print("open without shell ok")
