-- Verifies organ.link_search (org-link-search): the string primitives,
-- heading reading, each step of the search against results Emacs 31.1
-- gave for the same input, the heading query-to-create writes, and a
-- time bound on a large document.
-- Run via: nvim --headless -l tests/link_search_test.lua

local root = vim.fn.getcwd()
dofile(root .. "/tests/_bootstrap.lua")

local ls = require("organ.link_search")

local function eq(got, want, what)
  assert(
    vim.deep_equal(got, want),
    string.format("%s: got %s, want %s", what, vim.inspect(got), vim.inspect(want))
  )
end

-- Primitives.
eq(ls.normalize("  Foo [1/2]  bar\t[%]baz [/] [3/] [50%] "), "Foo bar baz", "normalize")
eq(ls.normalize("a[x/2]b"), "a[x/2]b", "normalize leaves non-cookies")
eq(ls.words(" a\fb\vc\r\nd  "), { "a", "b", "c", "d" }, "words")
eq(ls.upcase("Straße ﬁle ı ǆ ς é"), "STRASSE FILE ı Ǆ Σ É", "upcase")

-- Heading text as `(org-get-heading t t t t)' gives it.
local KW = { "TODO", "DONE" }
for _, c in ipairs({
  { "* TODO [#A] COMMENT Foo   bar :t:", "Foo   bar" },
  { "* TODOx", "TODOx" },
  { "* TODO", "" },
  { "* [#A]", "" },
  { "* COMMENT", "COMMENT" },
  { "* :tag:", "" },
  { "* a :b:c:", "a" },
  { "* [#65] x", "[#65] x" },
  { "* comment x", "comment x" },
  { "** DONE  [#64]  y\t:a-b:", "y\t:a-b:" },
  { "* x :é:b:  ", "x" },
}) do
  eq(ls.heading_text(c[1], KW), c[2], "heading_text " .. c[1])
end

-- Each case: text, search string, options, expected result (Emacs 31.1).
local function S(text, s, want, opts)
  opts = opts or {}
  local doc = ls.doc(text, { org = opts.org ~= false, todo_keywords = KW })
  local r = ls.search(doc, s, { must_match = opts.must, avoid = opts.avoid })
  r.step = nil
  eq(r, want, string.format("search %q in %q", s, text))
end

local function at(kind, row, col)
  return { kind = kind, row = row, col = col }
end

local function err(message)
  return { kind = "error", message = message }
end

-- Step 0.
S("x\n* Foo\n", "  ", err('Invalid search string "  "'))

-- Step 1: custom IDs.
S("x\n* Foo\n:PROPERTIES:\n:CUSTOM_ID: My-Id\n:END:\n", "#my-id", at("dedicated", 1, 0))
S(":PROPERTIES:\n:CUSTOM_ID: top\n:END:\n* A\n", "#top", at("dedicated", 0, 0))
S("# c\n#\n:properties:\n:custom_id: top\n:end:\n", "#top", at("dedicated", 0, 0))
S("\n:PROPERTIES:\n:CUSTOM_ID: a\n:END:\n* h\n", "#a", err("No match for custom ID: a"))
S(
  "* h\nSCHEDULED: <2026-05-04 Mon>\n:PROPERTIES:\n:CUSTOM_ID: a\n:END:\n",
  "#a",
  at("dedicated", 0, 0)
)
S("* h\nbody\n:PROPERTIES:\n:CUSTOM_ID: a\n:END:\n", "#a", err("No match for custom ID: a"))
S("x\n*Foo\n:PROPERTIES:\n:CUSTOM_ID: a\n:END:\n", "#a", err("No match for custom ID: a"))
S("x\n*Foo\n:PROPERTIES:\n:CUSTOM_ID: a\n:END:\n", "#a", at("dedicated", 1, 0), { org = false })

-- Step 2: coderefs.
S("#+begin_example -n -r\nabc (ref:sy)\n#+end_example\n", "(sy)", at("dedicated", 1, 4))
S('#+begin_src elisp -l "[[%s]]"\nabc [[ly]]\n#+end_src\n', "(ly)", at("dedicated", 1, 4))
S("#+NAME: x (ref:sy)\n#+begin_example\nabc\n#+end_example\n", "(sy)", at("dedicated", 0, 10))
S("x (ref:sy)\n", "(sy)", err("No match for coderef: sy"))
S("#+begin_example (ref:)\nfoo\n#+end_example\n", "()", at("dedicated", 0, 16))
-- BL-133: Emacs hangs here.
S("x\n", "()", err("No match for coderef: "))

-- Step 3.
S("x\n* foo\n", "/f.o/", { kind = "occur", regexp = "f.o", org = true })

-- Step 4: targets.
S("x\n#+begin_src elisp\n<<foo>>\n#+end_src\nA <<foo>> b\n", "foo", at("dedicated", 4, 2))
S("x =<<foo>>= y\n* foo\n", "foo", at("dedicated", 1, 0))
S("x\n# <<foo>>\n* foo\n", "foo", at("dedicated", 2, 0))
S("x\n<<<foo>>>\n* foo\n", "foo", at("dedicated", 2, 0))
S("x\n\t日本 <<foo>>\n", "foo", at("dedicated", 1, 4))
S("a <<foo\n  bar>> b\n", "foo bar", {
  kind = "create",
  title = "foo bar",
  message = "No match for fuzzy expression: foo bar",
})

-- Step 5: names.
S("x\n#+NAME: foo\n\n| a |\n#+NAME: foo\n| b |\n", "foo", at("dedicated", 4, 0))
S("x\n#+NAME: a\n#+NAME: b\n| a |\n", "a", err("No match for fuzzy expression: a"), { must = true })
S("x\n#+NAME: \n| a |\n", "\f", at("dedicated", 1, 0), { must = false })

-- Step 6: headlines.
S(
  "x\n* Foo [1/2]\n",
  "*Foo [1/2]",
  err("No match for fuzzy expression: *Foo [1/2]"),
  { must = true }
)
S("x\n* Foo [1/2]\n", "*Foo", at("dedicated", 1, 0))
S("x\n* Straße\n", "*STRASSE", err("No match for fuzzy expression: *STRASSE"), { must = true })
S("x\n* Straße\n", "*straße", at("dedicated", 1, 0))
S("x\n* TODO [#A] COMMENT Foo   bar :t:\n", "*foo bar", at("dedicated", 1, 0))
S("a\n* \n", "\f", at("dedicated", 1, 0), { must = true })

-- Steps 7 and 8.
S("a\n* h\n", "new", {
  kind = "create",
  title = "new",
  message = "No match for fuzzy expression: new",
})
S("a\n* h\n", "*New  Thing", {
  kind = "create",
  title = "New  Thing",
  message = "No match for fuzzy expression: *New  Thing",
})
S("a\n* h\nfoo bar\n", "foo", err("No match for fuzzy expression: foo"), { must = true })
S("a\n* h\nfoo bar\n", "*foo", err("No match for fuzzy expression: *foo"), { must = false })

-- Step 9: text search.
S("a\nfoo bar\n", "foo   bar", at("fuzzy", 1, 0), { org = false })
S("a\n* h\nfoo bar\n", "foo", at("fuzzy", 2, 0), { must = false })
S("a\n[[target][desc]] foo\n", "target", at("fuzzy", 1, 2), { org = false })
S("x\n[[foo foo foo]]\n", "foo foo", err("No match for fuzzy expression: foo foo"), {
  org = false,
  avoid = 5,
})
S("a\n* h\n", "\f", at("fuzzy", 0, 0), { org = false })

-- BL-134: a form-feed outline heading in a non-Org buffer.
S("x\n\f\n:PROPERTIES:\n:CUSTOM_ID: a\n:END:\n", "#a", at("dedicated", 1, 0), { org = false })

-- Drawers, coderef switches and affiliated keywords, as Emacs 31.1 reads
-- them.
S(
  "* h\n:PROPERTIES:\n:A: 1\nnot a property\n:CUSTOM_ID: a\n:END:\n",
  "#a",
  err("No match for custom ID: a")
)
S("* h\n:PROPERTIES:\n:CUSTOM_ID: a\n", "#a", err("No match for custom ID: a"))
S("* h\n:PROPERTIES:\n:CUSTOM_ID: \n:END:\n", "#", at("dedicated", 0, 0))
S(
  "* h\nbody\n:PROPERTIES:\n:CUSTOM_ID: a\n:END:\n* k\n:PROPERTIES:\n:CUSTOM_ID: a\n:END:\n",
  "#a",
  at("dedicated", 5, 0)
)
S("#+begin_example\nx (ref:two words)\n#+end_example\n", "(two words)", at("dedicated", 1, 2))
S(
  "#+begin_example\nx (ref:two\twords)\n#+end_example\n",
  "(two words)",
  err("No match for coderef: two words")
)
S('#+begin_src sh -l "%s-%s"\nx lab-lab\n#+end_src\n', "(lab)", at("dedicated", 1, 2))
S("x (ref:a)\n#+begin_example\ny (ref:a)\n#+end_example\n", "(a)", at("dedicated", 2, 2))
for _, begin in ipairs({
  '#+begin_src -l "<%s>"',
  '#+begin_src elisp :var y=1 -l "<%s>"',
  '#+begin_src elisp -l  "<%s>"',
}) do
  S(begin .. "\nfoo <x>\n#+end_src\n", "(x)", err("No match for coderef: x"))
end
for _, begin in ipairs({
  '#+begin_src elisp -L "<%s>"',
  '#+begin_src elisp -l "<%S>"',
  '#+begin_example -L "<%s>"',
}) do
  S(
    begin .. "\nfoo <x>\n#+end_" .. (begin:find("example") and "example" or "src") .. "\n",
    "(x)",
    at("dedicated", 1, 4)
  )
end
S("x\n* foo\n", "/f.o/", { kind = "occur", regexp = "f.o", org = false }, { org = false })
S("a <<>> b\n", "\f", {
  kind = "create",
  title = "\f",
  message = "No match for fuzzy expression: \f",
})
S("x\nfoo bar\n", "foo", at("fuzzy", 1, 0), { org = false, avoid = 5 })
S("x\nfoo bar\n", "foo", err("No match for fuzzy expression: foo"), { org = false, avoid = 4 })
for _, c in ipairs({
  { "#+NAME: foo\n# comment\n", "foo" },
  { "#+NAME: foo\nCLOCK: [2024-01-01 Mon 10:00]\n", "foo" },
  { "#+NAME: foo\n* h\n", "foo" },
  { "#+NAME: foo\n#+NAME: bar\n# c\n", "bar" },
  { "#+NAME: foo\n#\n| a |\n", "foo" },
}) do
  S(c[1], c[2], err("No match for fuzzy expression: " .. c[2]), { must = true })
end

-- TODO keywords holding regexp characters, and one a prefix of another.
local function H(text, kws, s, want)
  local r = ls.search(ls.doc(text, { org = true, todo_keywords = kws }), s, {})
  r.step = nil
  eq(r, want, "search " .. s .. " in " .. text)
end
H("#+TODO: A.B C+ | D*\n* C+ hello\n", { "A.B", "C+", "D*" }, "*hello", at("dedicated", 1, 0))
H(
  "#+TODO: TODO TODO2 | DONE\n* TODO2 hello\n",
  { "TODO", "TODO2", "DONE" },
  "*hello",
  at("dedicated", 1, 0)
)

-- Creating the heading (query-to-create answered yes).
for _, c in ipairs({
  { "a\n* h\nb", "a\n* h\nb\n* new\n", 3 },
  { "a\n* h\nb\n\n\n", "a\n* h\nb\n* new\n", 3 },
  { "a\n\n* h\nb\n", "a\n\n* h\nb\n\n* new\n", 5 },
  { "a\n\n* h\nb\n\n", "a\n\n* h\nb\n\n* new\n", 5 },
  { "a\n\n* h\nb\n\n\n", "a\n\n* h\nb\n\n\n* new\n", 6 },
  { "a\n* h", "a\n* h\n* new\n", 2 },
  { "a\n\n* h", "a\n\n* h\n\n* new\n", 4 },
  { "plain\n", "plain\n* new\n", 1 },
  { "", "* new\n", 0 },
  { "a\n\n* h\nb  \t", "a\n\n* h\nb  \t\n\n* new\n", 5 },
  { "* A\nfoo\n", "* A\nfoo\n* new\n", 2 },
  { "* A\nfoo\n\n", "* A\nfoo\n\n* new\n", 3 },
  { "* A\nfoo\n  ", "* A\nfoo\n  \n* new\n", 3 },
  { "  \n\t\n", "  \n* new\n", 1 },
  { "a\n\n* h\nb\n\r\n", "a\n\n* h\nb\n\n* new\n", 5 },
  { "a\n\n* h\nb\n  \n", "a\n\n* h\nb\n  \n* new\n", 5 },
}) do
  local e = ls.create_edit(ls.doc(c[1], {}), "new")
  eq({ e.text, e.row }, { c[2], c[3] }, "create_edit " .. vim.inspect(c[1]))
end

-- A large document: one search per step within 2 s, failing, not hanging.
local lines = {}
for i = 1, 20000 do
  lines[i] = (i % 50 == 0) and ("* Heading number " .. i) or ("plain line " .. i .. " alpha beta")
end
lines[#lines + 1] = '#+begin_example -l "[%s]"\nend line [lab]\n#+end_example'
lines[#lines + 1] = ":PROPERTIES:\n:CUSTOM_ID: far\n:END:"
local big = ls.doc(table.concat(lines, "\n") .. "\n", { org = true, todo_keywords = KW })
for _, s in ipairs({
  "#far",
  "(lab)",
  "/x/",
  "nothing here",
  "*Heading number 19950",
  "line 19999 alpha",
}) do
  local t0 = vim.uv.hrtime()
  ls.search(big, s, { must_match = false })
  local ms = (vim.uv.hrtime() - t0) / 1e6
  assert(ms < 2000, string.format("search %q took %.0f ms on 20000 lines", s, ms))
end

-- Inputs on which a backtracking search takes exponential or quadratic
-- time: a long heading the prefilter must reject, and a long run of
-- blanks before a coderef.
local function bounded(text, s, what)
  local t0 = vim.uv.hrtime()
  ls.search(ls.doc(text, { org = true, todo_keywords = KW }), s, { must_match = true })
  local ms = (vim.uv.hrtime() - t0) / 1e6
  assert(ms < 2000, string.format("%s took %.0f ms", what, ms))
end
bounded(
  "* " .. string.rep("a ", 400) .. "\n",
  "*a a a a b",
  "prefilter on an 800-character heading"
)
bounded(
  "#+begin_example\nx" .. string.rep(" ", 8000) .. "y\n#+end_example\n",
  "( )",
  "coderef after 8000 blanks"
)

print("link_search_test: ok")
