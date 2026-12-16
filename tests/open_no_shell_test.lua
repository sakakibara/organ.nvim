-- Opening an image or URL in the system handler must not let a command
-- interpreter parse the target: `&` in a file name or URL is text.
-- Run via: nvim --headless -l tests/open_no_shell_test.lua

local root = vim.fn.getcwd()
dofile(root .. "/tests/_bootstrap.lua")

local shell_open = require("organ.shell_open")

assert(
  shell_open.encode_url('https://h/?a= 1"&b\t') == "https://h/?a=%201%22&b%09",
  "encode_url: " .. shell_open.encode_url('https://h/?a= 1"&b\t')
)
assert(
  shell_open.encode_url("https://h/a%20b?x=1&y=2") == "https://h/a%20b?x=1&y=2",
  "encode_url keeps a valid URL"
)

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
local function opened(start, what)
  local result
  start(function(ok, err)
    result = { ok = ok, err = err }
  end)
  vim.wait(10000, function()
    return result ~= nil
  end)
  if not result then
    failures[#failures + 1] = what .. ": no result"
  elseif not result.ok then
    failures[#failures + 1] = what .. ": " .. tostring(result.err)
  end
end

local file = dir .. "/a&mkdir,pwned1&b.txt"
vim.fn.writefile({ "x" }, file)
opened(function(cb)
  require("organ.image")._open_in_system(file, cb)
end, "image open")

for i, url in ipairs({
  "https://example.invalid/?a=1&mkdir,pwned2&b=2",
  'https://example.invalid/?a= 1"&mkdir pwned3&"',
}) do
  opened(function(cb)
    shell_open.open(shell_open.encode_url(url), cb)
  end, "url open " .. i)
end

for _, name in ipairs({ "pwned1", "pwned2", "pwned3" }) do
  if wait_marker(name) then
    failures[#failures + 1] = name .. " exists: a command ran"
  end
end

-- Following a URL link goes through the encoder and this opener.
local real = shell_open.open
local seen
shell_open.open = function(target)
  seen = target
end
require("organ.link").dispatch({ kind = "url", url = 'https://example.invalid/?q="x y"' })
shell_open.open = real
if seen ~= "https://example.invalid/?q=%22x%20y%22" then
  failures[#failures + 1] = "dispatch opened " .. tostring(seen)
end

assert(#failures == 0, table.concat(failures, "; "))
print("open without shell ok")
