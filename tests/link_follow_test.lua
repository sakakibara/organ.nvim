-- Following internal links and `::' options through organ.link_search:
-- each kind lands where Emacs's org-link-search does, query-to-create
-- asks before writing (and leaves the buffer as it was when declined), a
-- fuzzy link never finds itself, the destination is revealed, `::NN'
-- reveals its line, a modified buffer is searched as it stands, and the
-- link picker searches the link's own file.
-- Run via: nvim --headless -l tests/link_follow_test.lua

-- The prompt and notifications are stubbed around each follow.
-- luacheck: ignore 122

local root = vim.fn.getcwd()
dofile(root .. "/tests/_bootstrap.lua")
dofile(root .. "/plugin/organ.lua")

local dir = vim.fn.resolve(vim.fn.tempname())
vim.fn.mkdir(dir, "p")
require("organ").setup({
  org_dir = dir,
  db_path = dir .. "/d.db",
  notify = true,
  scan_on_startup = false,
  debounce_ms = 0,
  watcher = { enabled = false },
})
vim.cmd("filetype plugin indent on")

local link = require("organ.link")
local marks = require("organ.fold.marks")

local failures = 0
local function check(label, ok, detail)
  if not ok then
    failures = failures + 1
    io.write("FAIL " .. label .. (detail and (": " .. tostring(detail)) or "") .. "\n")
  end
end

local function idle()
  for _ = 1, 4 do
    vim.wait(10)
  end
  marks.on_safe_state()
end

local n = 0
local function open(lines)
  n = n + 1
  local f = dir .. "/case" .. n .. ".org"
  vim.fn.writefile(lines, f)
  vim.cmd("silent! %bwipeout!")
  vim.cmd("edit " .. vim.fn.fnameescape(f))
  idle()
  return vim.api.nvim_get_current_buf(), f
end

-- Follow the link holding `needle' on its line; report the cursor's line
-- text, its byte column, and what was notified.
local function follow(needle, answer)
  local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  for i, l in ipairs(lines) do
    local c = l:find(needle, 1, true)
    if c then
      vim.api.nvim_win_set_cursor(0, { i, c + 1 })
      break
    end
  end
  local notified, asked
  local orig_notify, orig_confirm = vim.notify, vim.fn.confirm
  vim.notify = function(msg)
    notified = msg
  end
  vim.fn.confirm = function(msg)
    asked = msg
    return answer or 2
  end
  link.follow()
  vim.notify, vim.fn.confirm = orig_notify, orig_confirm
  idle()
  local cur = vim.api.nvim_win_get_cursor(0)
  local text = vim.api.nvim_buf_get_lines(0, cur[1] - 1, cur[1], false)[1]
  return { text = text, col = cur[2], line = cur[1], notified = notified, asked = asked }
end

local DOC = {
  "#+STARTUP: overview",
  "Go [[*Target Heading]] and [[#my-id]] and [[(sy)]] and [[tgt]] and [[tbl]].",
  "Also [[nothing here]].",
  "* Other",
  "body other",
  "* TODO [#A] Target Heading [1/2] :tag:",
  ":PROPERTIES:",
  ":CUSTOM_ID: My-Id",
  ":END:",
  "Some text <<tgt>> here.",
  "#+NAME: tbl",
  "| a |",
  "#+begin_src emacs-lisp -n -r",
  "(setq x 1) (ref:sx)",
  "(setq y 2) (ref:sy)",
  "#+end_src",
}

-- Each internal link kind (BL-101..104).
do
  open(DOC)
  local r = follow("*Target Heading")
  check("[[*H]] lands on the heading", r.text == "* TODO [#A] Target Heading [1/2] :tag:", r.text)
  check(
    "[[*H]] heading is visible",
    vim.fn.foldclosed(r.line) == -1 or vim.fn.foldclosed(r.line) == r.line
  )
  check("[[*H]] body stays folded", vim.fn.foldclosed(r.line + 1) ~= -1)

  open(DOC)
  r = follow("#my-id")
  check(
    "[[#id]] lands on its heading, ignoring case",
    r.text == "* TODO [#A] Target Heading [1/2] :tag:",
    r.text
  )

  open(DOC)
  r = follow("(sy)")
  check(
    "[[(ref)]] lands on the coderef",
    r.text == "(setq y 2) (ref:sy)" and r.col == 11,
    vim.inspect(r)
  )
  check("[[(ref)]] line is visible", vim.fn.foldclosed(r.line) == -1)

  open(DOC)
  r = follow("[[tgt]]")
  check(
    "[[target]] lands on the target",
    r.text == "Some text <<tgt>> here." and r.col == 10,
    vim.inspect(r)
  )

  open(DOC)
  r = follow("[[tbl]]")
  check("[[name]] lands on #+NAME", r.text == "#+NAME: tbl", vim.inspect(r))
end

-- query-to-create (BL-102): declined, nothing changes; accepted, the
-- heading is appended and the cursor goes there.
do
  local buf = open(DOC)
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  local r = follow("nothing here", 2)
  check("asks before creating", r.asked == "No match - create this as a new heading?", r.asked)
  check("declined: buffer unchanged", vim.api.nvim_buf_get_changedtick(buf) == tick)
  check("declined: cursor stays", r.line == 3, r.line)
  check(
    "declined: Emacs's message",
    r.notified and r.notified:find("No match for fuzzy expression: nothing here", 1, true),
    r.notified
  )

  r = follow("nothing here", 1)
  local last = vim.api.nvim_buf_line_count(buf)
  check(
    "accepted: heading appended",
    vim.api.nvim_buf_get_lines(buf, last - 1, last, false)[1] == "* nothing here"
  )
  check("accepted: cursor on it", r.line == last and r.col == 0, vim.inspect(r))
end

-- A fuzzy link never finds itself (avoid-pos), with the text search.
do
  local buf = open({ "Link [[foo bar]] here.", "foo bar is here too." })
  require("organ.buf_config").set(buf, "links.search_must_match_exact_headline", false)
  local r = follow("foo bar]]")
  check("text search skips the link", r.line == 2 and r.col == 0, vim.inspect(r))
end

-- A modified buffer is searched as it stands; no :edit is run (BL-111).
do
  local buf = open(DOC)
  vim.api.nvim_buf_set_lines(buf, 4, 5, false, { "* Fresh" })
  local ok = pcall(function()
    vim.api.nvim_buf_set_lines(buf, 1, 2, false, { "Go [[*Fresh]] now." })
  end)
  check("edit applied", ok)
  local r = follow("*Fresh")
  check("modified buffer: lands on the new heading", r.text == "* Fresh", vim.inspect(r))
end

-- `::NN' jumps and reveals the line (BL-135); `::*H' searches the file.
do
  local _, target = open(DOC)
  local src = dir .. "/src.org"
  vim.fn.writefile({
    "See [[file:" .. target .. "::15]] and [[file:" .. target .. "::*Other]].",
  }, src)
  vim.cmd("silent! %bwipeout!")
  vim.cmd("edit " .. vim.fn.fnameescape(src))
  idle()
  local r = follow("::15")
  check("::NN goes to the line", r.line == 15, vim.inspect(r))
  check("::NN reveals the line", vim.fn.foldclosed(15) == -1)

  vim.cmd("edit " .. vim.fn.fnameescape(src))
  idle()
  r = follow("::*Other")
  check("::*H searches the visited file", r.text == "* Other", vim.inspect(r))
end

-- The link picker follows an internal link in the file it is written in,
-- and pushes the mark ring.
do
  local _, f = open(DOC)
  local other = dir .. "/elsewhere.org"
  vim.fn.writefile({ "* Elsewhere" }, other)
  vim.cmd("edit " .. vim.fn.fnameescape(other))
  idle()
  local pushed = false
  local ring = require("organ.mark_ring")
  local orig = ring.push
  ring.push = function(...)
    pushed = true
    return orig(...)
  end
  require("organ.find").actions_links.follow({
    target_type = "headline",
    target = "Target Heading",
    source = { file_path = f },
  })
  ring.push = orig
  local cur = vim.api.nvim_win_get_cursor(0)
  check(
    "picker: searches the link's file",
    vim.api.nvim_buf_get_name(0) == f,
    vim.api.nvim_buf_get_name(0)
  )
  check(
    "picker: lands on the heading",
    vim.api.nvim_buf_get_lines(0, cur[1] - 1, cur[1], false)[1]
      == "* TODO [#A] Target Heading [1/2] :tag:"
  )
  check("picker: pushes the mark ring", pushed)
end

-- Paths org-element reads as file links keep their `::' option (BL-105),
-- `~/' included.
do
  local kind, path, anchor = link.resolve("./other.org::*First")
  check("./ path splits ::", kind == "file" and path == "./other.org" and anchor == "*First")
  kind, path, anchor = link.resolve("~/x.org::*H")
  check("~/ path is a file link", kind == "file" and path == "~/x.org" and anchor == "*H")
  kind = link.resolve("~")
  check("~ is a file link", kind == "file")
  kind = link.resolve("~no-such-user-here/x")
  check("~unknown is fuzzy text", kind == "text")
end

-- A composing character before the link counts as Emacs counts it: the
-- link still does not find itself.
do
  local buf = open({ "Le\204\129 [[foo]] x", "foo here" })
  require("organ.buf_config").set(buf, "links.search_must_match_exact_headline", false)
  local r = follow("[[foo]]")
  check("composing character: link avoids itself", r.line == 2 and r.col == 0, vim.inspect(r))
end

-- `#+LINK' abbreviations expanding to an internal link search the
-- expansion.
do
  open({ "#+LINK: sec *%s", "Go [[sec:Intro]].", "* Intro", "body" })
  local r = follow("sec:Intro")
  check("abbreviation searches its expansion", r.text == "* Intro", vim.inspect(r))
  check("abbreviation: no create prompt", r.asked == nil, r.asked)
end

-- A buffer that cannot be written is never offered a heading.
do
  local buf = open({ "Go [[nowhere]].", "* A" })
  vim.bo[buf].modifiable = false
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  local r = follow("nowhere", 1)
  check("nomodifiable: no prompt", r.asked == nil, r.asked)
  check("nomodifiable: unchanged", vim.api.nvim_buf_get_changedtick(buf) == tick)
  check(
    "nomodifiable: no-match error",
    r.notified and r.notified:find("No match for fuzzy expression", 1, true),
    r.notified
  )
  vim.bo[buf].modifiable = true
  vim.bo[buf].readonly = true
  r = follow("nowhere", 1)
  check("readonly: no prompt", r.asked == nil, r.asked)
  check("readonly: unchanged", vim.api.nvim_buf_get_changedtick(buf) == tick)
end

-- A search string with a backslash may be a path the follow scan cut
-- short at an escaped bracket (BL-109): never created.
do
  local buf = open({ "Go [[foo\\]]].", "* A" })
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  local r = follow("foo", 1)
  check("backslash: no prompt", r.asked == nil, r.asked)
  check("backslash: unchanged", vim.api.nvim_buf_get_changedtick(buf) == tick)
end

-- A nested heading destination shows the heading, not its body.
do
  open({
    "#+STARTUP: overview",
    "Go [[*Deep]].",
    "* Top",
    "top body",
    "** Deep",
    "deep body",
    "* Next",
  })
  local r = follow("*Deep")
  check("nested: lands on the heading", r.text == "** Deep", vim.inspect(r))
  check(
    "nested: heading shown",
    vim.fn.foldclosed(r.line) == -1 or vim.fn.foldclosed(r.line) == r.line
  )
  check("nested: body stays folded", vim.fn.foldclosed(r.line + 1) ~= -1)
end

-- With the buffer in two windows, the window that followed the link is
-- the one revealed.
do
  local buf = open({
    "#+STARTUP: overview",
    "Go [[(ref)]].",
    "* A",
    "#+begin_example",
    "x (ref:ref)",
    "#+end_example",
  })
  vim.cmd("belowright split")
  idle()
  local win = vim.api.nvim_get_current_win()
  local r = follow("(ref)")
  check(
    "split: lands in this window",
    vim.api.nvim_get_current_win() == win and r.text == "x (ref:ref)",
    vim.inspect(r)
  )
  check("split: this window shows the line", vim.fn.foldclosed(r.line) == -1)
  vim.cmd("only")
  check("split: buffer kept", vim.api.nvim_get_current_buf() == buf)
end

-- `::0' and `::NN' past the end, query-to-create through `file:', a
-- target's column through `file:', and an empty versus a one-newline file.
do
  local _, target = open({ "* A", "Some <<tgt>> text." })
  local empty, nl = dir .. "/empty.org", dir .. "/nl.org"
  vim.fn.writefile({}, empty, "b")
  local f = assert(io.open(nl, "wb"))
  f:write("\n")
  f:close()
  local src = dir .. "/src2.org"
  vim.fn.writefile({
    "[[file:" .. target .. "::0]] [[file:" .. target .. "::99]] [[file:" .. target .. "::tgt]]",
    "[[file:" .. target .. "::fresh words]] [[file:" .. empty .. "::T]] [[file:" .. nl .. "::T]]",
  }, src)
  local function from_src(needle, answer)
    vim.cmd("silent! %bwipeout!")
    vim.cmd("edit " .. vim.fn.fnameescape(src))
    idle()
    return follow(needle, answer)
  end
  -- The target is already open with its cursor on line 2.
  vim.cmd("silent! %bwipeout!")
  vim.cmd("edit " .. vim.fn.fnameescape(target))
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  vim.cmd("edit " .. vim.fn.fnameescape(src))
  idle()
  local r = follow("::0]")
  check(
    "::0 goes to line 1",
    r.line == 1 and vim.api.nvim_buf_get_name(0) == target,
    vim.inspect(r)
  )
  r = from_src("::99")
  check("::99 goes to the last line", r.line == 2, vim.inspect(r))
  r = from_src("::tgt")
  check("file:X::target lands on its column", r.line == 2 and r.col == 5, vim.inspect(r))
  r = from_src("::fresh words", 1)
  check("file:X::words creates on yes", r.text == "* fresh words", vim.inspect(r))
  r = from_src("empty.org::T", 1)
  check(
    "empty file: heading alone",
    table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "|") == "* T",
    vim.inspect(r)
  )
  r = from_src("nl.org::T", 1)
  check(
    "one-newline file: kept",
    table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "|") == "|* T",
    vim.inspect(r)
  )
end

-- Non-Org files: `::words' lands on the match's column; `::*H' is a word
-- search; no prompt.
do
  local txt = dir .. "/notes.txt"
  vim.fn.writefile({ "intro", "* Head here", "a needle word" }, txt)
  local src = dir .. "/src3.org"
  vim.fn.writefile({ "[[file:" .. txt .. "::needle]] [[file:" .. txt .. "::*Head]]" }, src)
  vim.cmd("silent! %bwipeout!")
  vim.cmd("edit " .. vim.fn.fnameescape(src))
  idle()
  local r = follow("::needle")
  check("txt ::words at the match", r.line == 3 and r.col == 2 and r.asked == nil, vim.inspect(r))
  vim.cmd("edit " .. vim.fn.fnameescape(src))
  idle()
  r = follow("::*Head")
  check("txt ::*H is a word search", r.line == 2 and r.col == 2, vim.inspect(r))
end

-- `#id' and `(ref)' that match nothing report Emacs's messages.
do
  open({ "Go [[#nope]] and [[(nope)]].", "* A" })
  local r = follow("#nope")
  check(
    "#id miss",
    r.notified == "No match for custom ID: nope"
      or (r.notified or ""):find("No match for custom ID: nope", 1, true),
    r.notified
  )
  r = follow("(nope)")
  check("(ref) miss", (r.notified or ""):find("No match for coderef: nope", 1, true), r.notified)
end

-- `::*H' reads the file's text, not the index: a stale index does not
-- decide where it lands (BL-107).
do
  local f = dir .. "/stale.org"
  vim.fn.writefile({ "* First", "* Target" }, f)
  require("organ").scan_blocking(dir, 5000)
  vim.fn.writefile({ "* Inserted", "* First", "* Target" }, f)
  local src = dir .. "/src4.org"
  vim.fn.writefile({ "[[file:" .. f .. "::*Target]]" }, src)
  vim.cmd("silent! %bwipeout!")
  vim.cmd("edit " .. vim.fn.fnameescape(src))
  idle()
  local r = follow("::*Target")
  check("stale index: lands by the text", r.line == 3 and r.text == "* Target", vim.inspect(r))
end

vim.fn.delete(dir, "rf")
if failures > 0 then
  io.write(failures .. " failure(s)\n")
  os.exit(1)
end
io.write("link_follow_test: ok\n")
os.exit(0)
