-- Opening an image or URL in the system handler must not let a command
-- interpreter parse the target: `&` in a file name or URL is text.
-- Windows only (elsewhere the opener gets the target as one argv entry).
-- Run via: nvim --headless -l tests/open_no_shell_test.lua

local root = vim.fn.getcwd()
dofile(root .. "/tests/_bootstrap.lua")

if vim.fn.has("win32") ~= 1 then
  print("open without shell: skipped (not Windows)")
  return
end

local dir = vim.fn.tempname()
vim.fn.mkdir(dir, "p")
vim.fn.chdir(dir)

local failures = {}
local function no_marker(name, what)
  vim.wait(3000, function()
    return vim.uv.fs_stat(dir .. "/" .. name) ~= nil
  end)
  if vim.uv.fs_stat(dir .. "/" .. name) then
    failures[#failures + 1] = what .. " ran a command: " .. name .. " exists"
  end
end

local file = dir .. "/a&mkdir,pwned1&b.txt"
vim.fn.writefile({ "x" }, file)
require("organ.image")._open_in_system(file)
no_marker("pwned1", "image open")

require("organ.link").dispatch({
  kind = "url",
  url = "https://example.invalid/?a=1&mkdir,pwned2&b=2",
})
no_marker("pwned2", "url open")

require("organ.link").dispatch({
  kind = "url",
  url = 'https://example.invalid/?a= 1"&mkdir pwned3&"',
})
no_marker("pwned3", "quoted url open")

assert(#failures == 0, table.concat(failures, "; "))
print("open without shell ok")
