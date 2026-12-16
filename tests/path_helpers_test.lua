-- Pure unit: organ.path normalize / is_absolute / join, on both platform
-- rules.  Run via: nvim --headless -l tests/path_helpers_test.lua

local root = vim.fn.getcwd()
dofile(root .. "/tests/_bootstrap.lua")

local path = require("organ.path")

local function eq(got, want, what)
  assert(got == want, what .. ": got " .. vim.inspect(got) .. ", want " .. vim.inspect(want))
end

-- Outside Windows each helper is the expression organ used before it.
local corpus = {
  "/a/b.org",
  "/a/b/",
  "//a/b",
  "/a/../b",
  "/a/./b",
  "a.org",
  "./a.org",
  "../a.org",
  "~/a.org",
  "~user/a.org",
  "~a.org",
  "a\\b.org",
  "C:/x.org",
  "C:\\x.org",
  "\\x.org",
}
for _, p in ipairs(corpus) do
  eq(path.normalize(p, false), p, "unix normalize " .. p)
  eq(path.is_absolute(p, false), p:sub(1, 1) == "/", "unix is_absolute " .. p)
  local old = p:sub(1, 1) == "/" and p or ("/d" .. "/" .. p)
  eq(path.join("/d", p, false), old, "unix join " .. p)
end
eq(path.normalize(nil, false), nil, "nil")
eq(path.normalize("", true), nil, "empty")
eq(path.is_absolute(nil, true), false, "nil is not absolute")

-- Windows spelling.
local win = {
  { "C:\\Users\\x\\a.org", "C:/Users/x/a.org" },
  { "c:/Users/x", "C:/Users/x" },
  { "C:\\Users/x\\", "C:/Users/x" },
  { "C:\\", "C:/" },
  { "C:/", "C:/" },
  { "C:\\\\a\\\\\\b", "C:/a/b" },
  { "\\\\srv\\share\\a.org", "//srv/share/a.org" },
  { "//srv//share/", "//srv/share" },
  { "\\x\\y", "/x/y" },
  { "a\\b", "a/b" },
  { "~\\a", "~/a" },
  { "C:/a/../b", "C:/a/../b" },
}
for _, c in ipairs(win) do
  eq(path.normalize(c[1], true), c[2], "win normalize " .. c[1])
  eq(path.normalize(c[2], true), c[2], "win normalize idempotent " .. c[2])
end

for _, p in ipairs({ "C:/x", "c:\\x", "/x", "\\x", "//srv/share", "\\\\srv\\share" }) do
  eq(path.is_absolute(p, true), true, "win absolute " .. p)
end
for _, p in ipairs({ "x", "./x", "..\\x", "C:x", "~/x", "" }) do
  eq(path.is_absolute(p, true), false, "win relative " .. p)
end

eq(path.join("C:\\org", "a.org", true), "C:/org/a.org", "win join relative")
eq(path.join("C:/org", "sub\\a.org", true), "C:/org/sub/a.org", "win join backslash rel")
eq(path.join("C:/org", "D:\\x\\a.org", true), "D:/x/a.org", "win join absolute")
eq(path.join("C:/", "a.org", true), "C:/a.org", "win join drive root")
eq(path.join("C:/org/", "a.org", true), "C:/org/a.org", "win join trailing dir")
eq(path.join("//srv/share", "a.org", true), "//srv/share/a.org", "win join unc")
eq(path.join("C:/org", "\\a.org", true), "/a.org", "win join drive-relative")

-- canonical on the running system: the platform spelling, and stable.
local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp, "p")
local c = path.canonical(tmp)
eq(path.canonical(c), c, "canonical idempotent")
eq(path.normalize(c), c, "canonical is normalized")
assert(path.is_absolute(c), "canonical is absolute: " .. c)
if vim.fn.has("win32") == 1 then
  assert(not c:find("\\", 1, true), "no backslash: " .. c)
  eq(path.canonical(tmp:gsub("/", "\\") .. "\\"), c, "backslash spelling")
end

print("path helpers ok")
