-- link-search gate: a differential fuzz of `organ.link_search' against
-- Emacs's `org-link-search' (see NORMALIZE.md).  G1 compares the
-- element facts organ reads from its grammar with org-element's; G2
-- compares every search's result under each must-match option.

local root = vim.fn.getcwd()
dofile(root .. "/tests/_bootstrap.lua")

local ls = require("organ.link_search")

local SEEDS = { 1, 2, 3, 4, 5 }
local DOCS = 120
local HANG_SECONDS = 3

-- Accepted differences, each an inventory ID whose ruling allows it.
local CLASSES = { ["BL-133"] = true, ["BL-134"] = true }

-- Shapes the generator leaves out while the grammar diverges from
-- org-element there: each names a FIX entry and lapses once that entry's
-- index row is `pass'.
local AVOID = {
  ["PR-8"] = "targets in headings, table cells, item tags, verse blocks and #+CAPTION",
  ["PR-9"] = "blocks and #+NAME inside list items",
  ["PR-10"] = "unterminated blocks and headings inside blocks",
  ["PR-11"] = "a block closed by another block's end line",
  ["PR-12"] = "an end line with trailing text",
  ["PR-21"] = "#+NAME before #+TBLFM or #+CALL",
  ["PR-53"] = "#+NAME aliases (DATA, LABEL, RESNAME, SOURCE, SRCNAME, TBLNAME)",
  ["PR-54"] = "targets with brackets, after an extra <, or in an inline footnote",
}

local function new_rng(seed)
  local s = seed * 7919 % 2147483646 + 1
  local function next_s()
    s = s * 48271 % 2147483647
    return s
  end
  return function(lo, hi)
    return lo + next_s() % (hi - lo + 1)
  end
end

local problems = {}

local function read_tsv(path, fn)
  for l in io.lines(path) do
    if not l:match("^#") then
      fn(vim.split(l, "\t", { plain = true }))
    end
  end
end

local ids = {}
read_tsv(root .. "/tests/conformance/ids.tsv", function(f)
  ids[f[1]] = { ruling = f[2], step = f[3], oracle = f[4] }
end)

local index_status = {}
for _, path in ipairs(vim.fn.glob(root .. "/tests/conformance/*/index.tsv", false, true)) do
  read_tsv(path, function(f)
    if f[1] and f[3] then
      index_status[f[1]] = f[3]
    end
  end)
end
read_tsv(root .. "/tests/conformance/index.tsv", function(f)
  if f[1] and f[3] then
    index_status[f[1]] = f[3]
  end
end)

for id in pairs(CLASSES) do
  local r = ids[id]
  if not r then
    problems[#problems + 1] = id .. " is not in ids.tsv"
  elseif not (r.ruling:match("KEEP") or r.oracle == "organ-target") then
    problems[#problems + 1] = id .. " is ruled " .. r.ruling .. " with oracle " .. r.oracle
  end
end

local avoiding = {}
for id in pairs(AVOID) do
  local r = ids[id]
  if not r or r.ruling ~= "FIX" then
    problems[#problems + 1] = id .. " avoided but not ruled FIX in ids.tsv"
  elseif vim.env.LINK_SEARCH_NO_AVOID then
    avoiding[id] = nil
  elseif index_status[id] == "pass" then
    problems[#problems + 1] = id .. " passes now: remove its avoidance from the link-search gate"
  else
    avoiding[id] = true
  end
end

-- Generator

local WORDS = {
  "x.y",
  "a*b",
  "alpha",
  "Beta",
  "gamma",
  "DELTA",
  "foo",
  "bar",
  "baz",
  "échec",
  "Жук",
  "жук",
  "Straße",
  "STRASSE",
  "ﬁle",
  "ıdea",
  "İz",
  "ςx",
  "ΣX",
  "ǅa",
  "日本",
}

local function pick(int, t)
  return t[int(1, #t)]
end

local function phrase(int)
  local n = int(1, 3)
  local out = {}
  for i = 1, n do
    out[i] = pick(int, WORDS)
  end
  return out
end

local function join(int, ws)
  local out = {}
  for i, w in ipairs(ws) do
    if i > 1 then
      out[#out + 1] = pick(int, { " ", " ", "  ", "\t" })
    end
    out[#out + 1] = w
  end
  return table.concat(out)
end

local COOKIES = { "[1/2]", "[/]", "[%]", "[3/]", "[50%]" }
local PRIORITIES = { "[#A]", "[#7]", "[#64]", "[#65]", "[#a]" }
local FMTS = { nil, "[%s]", "<<%s>>", "%s-%s", "(.*%s)", "ref %s", "<%S>", "%S|%s" }

local function heading(int, names)
  local parts = { string.rep("*", int(1, 3)) }
  local kw = int(1, 6)
  if kw == 1 then
    parts[#parts + 1] = "TODO"
  elseif kw == 2 then
    parts[#parts + 1] = "DONE"
  elseif kw == 3 then
    parts[#parts + 1] = "todo"
  end
  if int(1, 4) == 1 then
    parts[#parts + 1] = pick(int, PRIORITIES)
  end
  local c = int(1, 8)
  if c == 1 then
    parts[#parts + 1] = "COMMENT"
  elseif c == 2 then
    parts[#parts + 1] = "comment"
  end
  local ws = phrase(int)
  names.headings[#names.headings + 1] = ws
  local title = join(int, ws)
  if kw == 4 then
    title = "TODO" .. title
  end
  if int(1, 3) == 1 then
    local ck = pick(int, COOKIES)
    title = int(1, 2) == 1 and (title .. " " .. ck) or (ck .. title)
  end
  if c ~= 1 or int(1, 2) == 1 then
    parts[#parts + 1] = title
  end
  local line = table.concat(parts, pick(int, { " ", " ", "  " }))
  local t = int(1, 6)
  if t == 1 then
    line = line .. " :tag:"
  elseif t == 2 then
    line = line .. "\t:é:b:"
  elseif t == 3 then
    line = line .. " :a-b:"
  elseif t == 4 then
    line = line .. " :x:  "
  end
  return line
end

local function target_chunk(int, names)
  local ws = phrase(int)
  local name = join(int, ws)
  local ctx = int(1, 15)
  local exposed = true
  local text
  if ctx == 1 then
    text = "Text <<" .. name .. ">> more."
  elseif ctx == 2 then
    text = "- item <<" .. name .. ">>"
  elseif ctx == 3 then
    text = "=<<" .. name .. ">>= and ~<<" .. name .. ">>~"
  elseif ctx == 4 then
    text = "# <<" .. name .. ">>"
  elseif ctx == 5 then
    text = "#+begin_src sh\n<<" .. name .. ">>\n#+end_src"
  elseif ctx == 6 then
    text = "#+begin_example\n<<" .. name .. ">>\n#+end_example"
  elseif ctx == 7 then
    local b = pick(
      int,
      avoiding["PR-8"] and { "quote", "center", "foo" } or { "quote", "verse", "center", "foo" }
    )
    text = "#+begin_" .. b .. "\n  <<" .. name .. ">>\n#+end_" .. b
  elseif ctx == 8 then
    text = ":DRW:\n<<" .. name .. ">>\n:END:"
  elseif ctx == 9 then
    text = "#+TITLE: <<" .. name .. ">>"
  elseif ctx == 10 then
    text = "<<<" .. name .. ">>>"
  elseif ctx == 11 then
    text = "\t日本 <<" .. name .. ">>"
  elseif ctx == 15 and not avoiding["PR-54"] then
    local wrap = pick(int, { "x <<%s[q]>> y", "x <<<%s>> y", "x [fn::<<%s>>] y" })
    text = wrap:gsub("%%s", function()
      return name
    end)
    if wrap:find("%[q%]") then
      ws = vim.deepcopy(ws)
      ws[#ws] = ws[#ws] .. "[q]"
    end
  elseif ctx == 12 and not avoiding["PR-8"] then
    text = "| <<" .. name .. ">> |"
  elseif ctx == 13 and not avoiding["PR-8"] then
    text = "#+CAPTION: c <<" .. name .. ">>\n| a |"
  else
    text = "* Heading with <<" .. name .. ">>"
    if avoiding["PR-8"] then
      text = "Para <<" .. name .. ">>."
    end
  end
  if exposed then
    names.targets[#names.targets + 1] = ws
  end
  return text
end

local NAME_KEYS = { "NAME", "name", "TBLNAME", "SRCNAME", "RESNAME", "DATA", "LABEL", "SOURCE" }

local function named_chunk(int, names)
  local ws = phrase(int)
  local name = join(int, ws)
  names.names[#names.names + 1] = ws
  local key = int(1, 3) == 1 and pick(int, avoiding["PR-53"] and { "NAME", "name" } or NAME_KEYS)
    or "NAME"
  local kw = "#+" .. key .. ":" .. pick(int, { " ", " ", "  ", "\t" }) .. name
  local shape = int(1, 14)
  if shape == 9 then
    return kw
      .. "\n"
      .. pick(int, {
        "# comment",
        "#",
        "CLOCK: [2026-05-04 Mon 10:00]",
        "* Heading",
        "#+TITLE: t",
        "- item",
        ": fixed",
        "-----",
        ":DRW:\nx\n:END:",
        "[fn:1] note",
        "\\begin{equation}\nx\n\\end{equation}",
        "%%(diary-float t 1 1)",
      })
  elseif shape == 10 and not avoiding["PR-21"] then
    return kw .. "\n" .. pick(int, { "#+TBLFM: $1=2", "#+CALL: f()" })
  elseif shape == 11 and not avoiding["PR-9"] then
    return "- item\n  " .. kw .. "\n  | a |"
  elseif shape == 1 then
    return kw .. "\n\n| a |"
  elseif shape == 2 then
    return "#+begin_example\n" .. kw .. "\n#+end_example"
  elseif shape == 3 then
    return kw .. "\n#+NAME: other\n| b |"
  elseif shape == 4 then
    return "#+NAME: \n| c |"
  elseif shape == 5 then
    return kw .. "\n#+begin_src sh\necho\n#+end_src"
  elseif shape == 6 then
    return kw .. "\nA paragraph."
  end
  return kw .. "\n| a | b |"
end

local function drawer(int, id)
  local open = pick(int, { ":PROPERTIES:", ":properties:", "  :PROPERTIES:  " })
  local key = pick(int, { ":CUSTOM_ID:", ":custom_id:" })
  local close = pick(int, { ":END:", ":end:", " :END: " })
  return open .. "\n" .. key .. " " .. id .. "\n" .. close
end

local function custom_chunk(int, names)
  local id = pick(int, { "sec-a", "Sec-B", "x1", "日本", "a b" })
  names.ids[#names.ids + 1] = id
  local shape = int(1, 5)
  local h = heading(int, names)
  if shape == 1 then
    return h .. "\n" .. drawer(int, id)
  elseif shape == 2 then
    return h .. "\nSCHEDULED: <2026-05-04 Mon>\n" .. drawer(int, id)
  elseif shape == 3 then
    return h .. "\n\n" .. drawer(int, id)
  elseif shape == 4 then
    return h .. "\nbody\n" .. drawer(int, id)
  end
  return h .. "\n" .. drawer(int, id) .. "\nbody"
end

local function code_chunk(int, names)
  local label = pick(int, { "lab", "sy", "two words", "x" })
  names.labels[#names.labels + 1] = label
  local fmt = FMTS[int(1, #FMTS)]
  local kind = int(1, 2) == 1 and "src sh" or "example"
  local sw = { "" }
  if int(1, 2) == 1 then
    sw[#sw + 1] = "-n"
  end
  if int(1, 2) == 1 then
    sw[#sw + 1] = "-r"
  end
  if int(1, 3) == 1 then
    sw[#sw + 1] = "-k"
  end
  if fmt then
    sw[#sw + 1] = pick(int, { "-l", "-l", "-L", "-l " }) .. ' "' .. fmt .. '"'
  end
  local ref = (fmt or "(ref:%s)"):gsub("%%[sS]", function()
    return label
  end)
  local begin = "#+begin_" .. kind .. table.concat(sw, " ")
  local odd = int(1, 6)
  if kind == "src sh" and odd == 1 then
    begin = "#+begin_src" .. table.concat(sw, " ")
  elseif kind == "src sh" and odd == 2 then
    begin = "#+begin_src sh :var a=1" .. table.concat(sw, " ")
  elseif odd == 3 then
    begin = begin .. " :results output"
  end
  local shape = int(1, 10)
  local endk = kind == "example" and "example" or "src"
  if shape == 6 and not avoiding["PR-9"] then
    return "- item\n  " .. begin .. "\n  x " .. ref .. "\n  #+end_" .. endk
  elseif shape == 7 and not avoiding["PR-10"] then
    return pick(
      int,
      { begin .. "\nx " .. ref, begin .. "\n* inside\nx " .. ref .. "\n#+end_" .. endk }
    )
  elseif shape == 8 and not avoiding["PR-11"] then
    return begin .. "\nx " .. ref .. "\n#+end_" .. (endk == "src" and "example" or "src")
  elseif shape == 9 and not avoiding["PR-12"] then
    return begin .. "\nx " .. ref .. "\n#+end_" .. endk .. " " .. ref
  elseif shape == 1 then
    return begin .. " " .. ref .. "\nbody\n#+end_" .. endk
  elseif shape == 2 then
    return "#+NAME: blk " .. ref .. "\n" .. begin .. "\nbody\n#+end_" .. endk
  elseif shape == 3 then
    return "Text " .. ref .. "\n" .. begin .. "\nbody\n#+end_" .. endk
  end
  return begin .. "\nline one  " .. ref .. "\nline two\n#+end_" .. endk
end

local function link_chunk(int, names)
  local ws = pick(int, { names.headings, names.targets, names.names })[1] or phrase(int)
  local name = join(int, ws)
  if int(1, 2) == 1 then
    return "See [[" .. name .. "]] here.", name
  end
  return "See [[" .. name .. "][desc " .. name .. "]] here.", name
end

local function org_doc(int)
  local names = { headings = {}, targets = {}, names = {}, ids = {}, labels = {} }
  local chunks = {}
  if int(1, 2) == 1 then
    chunks[#chunks + 1] = "#+TODO: TODO NEXT | DONE"
  end
  if int(1, 6) == 1 then
    chunks[#chunks + 1] = pick(int, { "# c", "", "# c\n#" }) .. "\n" .. drawer(int, "top")
    names.ids[#names.ids + 1] = "top"
  end
  local links = {}
  for _ = 1, int(5, 12) do
    local k = int(1, 7)
    if k == 1 then
      chunks[#chunks + 1] = heading(int, names)
    elseif k == 2 then
      chunks[#chunks + 1] = target_chunk(int, names)
    elseif k == 3 then
      chunks[#chunks + 1] = named_chunk(int, names)
    elseif k == 4 then
      chunks[#chunks + 1] = custom_chunk(int, names)
    elseif k == 5 then
      chunks[#chunks + 1] = code_chunk(int, names)
    elseif k == 6 then
      local text, name = link_chunk(int, names)
      chunks[#chunks + 1] = text
      links[#links + 1] = { text = text, name = name }
    else
      chunks[#chunks + 1] = pick(int, { "Plain text here.", "", "alpha beta gamma" })
    end
  end
  local text = table.concat(chunks, pick(int, { "\n", "\n", "\n\n" }))
  text = text .. pick(int, { "\n", "\n", "", "\n\n", "\n  ", "\n\n\n" })
  return text, names, links
end

local function plain_doc(int)
  local names = { headings = {}, targets = {}, names = {}, ids = {}, labels = {} }
  local chunks = {}
  for _ = 1, int(4, 10) do
    local k = int(1, 7)
    if k == 1 then
      local ws = phrase(int)
      names.headings[#names.headings + 1] = ws
      chunks[#chunks + 1] = pick(int, { "*", "* ", "**" }) .. join(int, ws)
    elseif k == 2 then
      chunks[#chunks + 1] = pick(int, { "\f", "\fx", "\f\f" })
    elseif k == 3 then
      chunks[#chunks + 1] = target_chunk(int, names)
    elseif k == 4 then
      chunks[#chunks + 1] = named_chunk(int, names)
    elseif k == 5 then
      chunks[#chunks + 1] = code_chunk(int, names)
    elseif k == 6 then
      chunks[#chunks + 1] = custom_chunk(int, names)
    else
      chunks[#chunks + 1] = pick(int, { "plain words here", "foo bar baz", "" })
    end
  end
  return table.concat(chunks, "\n") .. "\n", names, {}
end

local function swap_case(int, s)
  if int(1, 3) ~= 1 then
    return s
  end
  return int(1, 2) == 1 and s:upper() or s:lower()
end

local function perturb(int, ws)
  local s = join(int, ws)
  local p = int(1, 6)
  if p == 1 and #ws > 1 then
    s = ws[1] .. "\n   " .. table.concat(ws, " ", 2)
  elseif p == 2 then
    s = s .. " " .. pick(int, COOKIES)
  end
  return swap_case(int, s)
end

local function searches(int, names, links, text)
  local out = {}
  local function add(s, avoid)
    out[#out + 1] = { s = s, avoid = avoid }
  end
  for _, ws in ipairs(names.headings) do
    add("*" .. perturb(int, ws))
    if int(1, 2) == 1 then
      add(perturb(int, ws))
    end
  end
  for _, ws in ipairs(names.targets) do
    add(perturb(int, ws))
  end
  for _, ws in ipairs(names.names) do
    add(perturb(int, ws))
  end
  for _, id in ipairs(names.ids) do
    add("#" .. swap_case(int, id))
  end
  for _, l in ipairs(names.labels) do
    add("(" .. l .. ")")
  end
  for _, lk in ipairs(links) do
    local s = text:find(lk.text, 1, true)
    if s then
      -- org-link-open passes the link's start (its "[[") plus 2.
      local open = text:find("[[", s, true)
      local avoid = vim.fn.strchars(text:sub(1, open - 1)) + 2
      add(lk.name, avoid)
      add("*" .. lk.name, avoid)
    end
  end
  add(pick(int, { "/al.*a/", "/x\\|y/", "//", "/[/" }))
  add(pick(int, { "zzz nothing", "*zzz", "\f", " ", "( )", "(\f)" }))
  return out
end

-- Organ side

require("organ").setup({
  db_path = vim.fn.tempname() .. ".db",
  notify = false,
  scan_on_startup = false,
  debounce_ms = 0,
  watcher = { enabled = false },
  todo = { sequences = { "TODO", "|", "DONE" } },
})
local todo = require("organ.todo")

local scratch = vim.api.nvim_create_buf(false, true)

local function keywords(text)
  vim.api.nvim_buf_set_lines(scratch, 0, -1, false, vim.split(text, "\n", { plain = true }))
  return todo.all_keywords(todo.effective_sequences(scratch))
end

local function organ_facts(doc, d, out)
  local T = doc.T
  for i = 1, #T - 1 do
    if T[i] == 62 and T[i + 1] == 62 then
      local t = ls.target_at(doc, i)
      out[#out + 1] = { "T", d, i, t and t.s or -1 }
    end
  end
  for row = 0, #doc.starts - 1 do
    local s, e = doc.starts[row + 1], (doc.starts[row + 2] or (#T + 1)) - 1
    local blank = true
    for k = s + 1, math.min(e, #T) do
      local c = T[k]
      if c ~= 32 and c ~= 9 and c ~= 10 then
        blank = false
        break
      end
    end
    if not blank and s < #T then
      local el = ls.element_at(doc, row)
      out[#out + 1] =
        { "E", d, row, el.block and 1 or 0, el.label_fmt or vim.NIL, el.name or vim.NIL }
    end
  end
end

local function organ_search(doc, d, i, q, out, cover)
  local results = {}
  for _, cfg in ipairs({ "q", "t", "nil" }) do
    local must = cfg == "q" and "query-to-create" or (cfg == "t")
    local r = ls.search(doc, q.s, { avoid = q.avoid, must_match = must })
    cover[r.step] = (cover[r.step] or 0) + 1
    if r.kind == "create" then
      out[#out + 1] = { "S", d, i, cfg, "!!", 0, 0, r.message, 1 }
      local e = ls.create_edit(doc, r.title)
      out[#out + 1] = { "S", d, i, "y", "created", e.row, 0, e.text, 1 }
    elseif r.kind == "error" then
      out[#out + 1] = { "S", d, i, cfg, "!!", 0, 0, r.message, 0 }
    elseif r.kind == "occur" then
      out[#out + 1] = { "S", d, i, cfg, "occur", 0, 0, r.regexp, 0 }
    else
      out[#out + 1] = { "S", d, i, cfg, r.kind, r.row, r.col, vim.NIL, 0 }
    end
    results[cfg] = r
  end
  return results
end

-- Run

if vim.fn.executable("emacs") ~= 1 then
  if vim.env.CI then
    io.write("conformance link-search: FAIL (emacs not installed, and CI must run the gate)\n")
    os.exit(1)
  end
  io.write("conformance link-search: SKIP (emacs not installed)\n")
  os.exit(0)
end

local dir = vim.fn.tempname()
vim.fn.mkdir(dir, "p")
local stats = { docs = 0, searches = 0, facts = 0, classed = 0, disagree = 0, hangs = 0 }
local cover = {}
local shown = 0

local function report(fmt, ...)
  stats.disagree = stats.disagree + 1
  shown = shown + 1
  if shown <= (tonumber(vim.env.LINK_SEARCH_SHOW) or 20) then
    problems[#problems + 1] = string.format(fmt, ...)
  end
end

local function emacs(inf, outf, seconds)
  local log = vim.fn.system({
    "env",
    "LC_ALL=C",
    "timeout",
    "-k",
    "2",
    tostring(seconds),
    "emacs",
    "--batch",
    "-Q",
    "-l",
    root .. "/tests/conformance/link-search/emacs.el",
    "--eval",
    string.format("(conformance-link-search-run %q %q)", inf, outf),
  })
  return vim.v.shell_error, log
end

local function encode(v)
  return vim.json.encode(v)
end

for _, seed in ipairs(SEEDS) do
  local int = new_rng(seed)
  local docs, solo = {}, {}
  for d = 1, DOCS do
    local org = int(1, 4) ~= 1
    local text, names, links
    if org then
      text, names, links = org_doc(int)
    else
      text, names, links = plain_doc(int)
    end
    if d % 25 == 0 then
      if int(1, 2) == 1 then
        text = "#+begin_example (ref:)\nfoo\n#+end_example\n" .. text
      end
      solo[#solo + 1] = { d = d - 1, text = text, org = org }
    end
    docs[d] = { text = text, org = org, searches = searches(int, names, links, text) }
  end

  local inf, outf = dir .. "/in.json", dir .. "/out.jsonl"
  vim.fn.writefile({ vim.json.encode({ docs = docs }) }, inf)
  local code, log = emacs(inf, outf, 900)
  if code ~= 0 then
    problems[#problems + 1] = string.format("emacs failed (exit %d): %s", code, log:sub(1, 2000))
    break
  end
  local want = {}
  for _, l in ipairs(vim.fn.readfile(outf)) do
    want[#want + 1] = l
  end

  local got = {}
  for d, doc in ipairs(docs) do
    stats.docs = stats.docs + 1
    local o =
      ls.doc(doc.text, { org = doc.org, todo_keywords = doc.org and keywords(doc.text) or {} })
    organ_facts(o, d - 1, got)
    for i, q in ipairs(doc.searches) do
      stats.searches = stats.searches + 1
      organ_search(o, d - 1, i - 1, q, got, cover)
    end
  end

  -- Keyed comparison: T facts by offset; E facts by row, on what the
  -- search consults (a #+NAME row's name, a row's block and format);
  -- S results in order per document and search.
  local function keyed(lines, decode)
    local t = { T = {}, E = {}, S = {} }
    for _, l in ipairs(lines) do
      local v = decode(l)
      if v[1] == "T" then
        t.T[v[2] .. ":" .. v[3]] = v
      elseif v[1] == "E" then
        t.E[v[2] .. ":" .. v[3]] = v
      else
        local key = v[2] .. ":" .. v[3]
        t.S[key] = t.S[key] or {}
        table.insert(t.S[key], v)
      end
    end
    return t
  end
  local W = keyed(want, vim.json.decode)
  local G = keyed(got, function(v)
    return vim.json.decode(encode(v))
  end)

  local function classify(doc, w)
    if doc.org then
      return nil
    end
    if
      w[1] == "S"
      and w[5] == "!!"
      and type(w[8]) == "string"
      and w[8]:match("^rx .*range error")
    then
      return "BL-134"
    end
    if w[1] == "T" and type(w[4]) == "string" and w[4]:match("^!! rx .*range error") then
      return "BL-134"
    end
    if
      w[1] == "E"
      and w[4] == "!!"
      and type(w[6]) == "string"
      and w[6]:match("^rx .*range error")
    then
      return "BL-134"
    end
    return nil
  end

  local function name_row(doc, row)
    local line = vim.split(doc.text, "\n", { plain = true })[row + 1] or ""
    return line:lower():match("^[ \t]*#%+name: ") ~= nil
  end

  -- BL-134 differences wait for Emacs's answer on the document with its
  -- form feeds turned into `*' (`*' and `\f' outline alike; neither starts
  -- an Org heading), which organ must give.
  local bl134 = {}
  local function differ(kind, key, w, g)
    local d = tonumber(key:match("^(%d+)")) + 1
    local doc = docs[d]
    local cls = w and classify(doc, w)
    if cls then
      bl134[#bl134 + 1] = { kind = kind, key = key, d = d }
      return
    end
    local q
    if kind == "S" then
      q = doc.searches[tonumber(key:match(":(%d+)$")) + 1]
    end
    report(
      "seed %d doc %d %s%s%s\n    text: %q\n    emacs: %s\n    organ: %s",
      seed,
      d - 1,
      kind,
      doc.org and "" or " (text-mode)",
      q and string.format(" search %q avoid %s", q.s, tostring(q.avoid)) or "",
      doc.text,
      w and encode(w) or "(none)",
      g and encode(g) or "(none)"
    )
  end

  for key, w in pairs(W.T) do
    stats.facts = stats.facts + 1
    if encode(w) ~= encode(G.T[key] or {}) then
      differ("T", key, w, G.T[key])
    end
  end
  for key, g in pairs(G.T) do
    if not W.T[key] then
      differ("T", key, nil, g)
    end
  end
  local function same_e(key, w, g)
    if not w or not g then
      return w == g
    end
    local d = tonumber(key:match("^(%d+)")) + 1
    local row = tonumber(key:match(":(%d+)$"))
    local same = w[4] == g[4]
    if same and w[4] == 1 then
      same = encode(w[5]) == encode(g[5])
    end
    if same and name_row(docs[d], row) then
      same = encode(w[6]) == encode(g[6])
    end
    return same
  end
  for key, w in pairs(W.E) do
    stats.facts = stats.facts + 1
    if not same_e(key, w, G.E[key]) then
      differ("E", key, w, G.E[key])
    end
  end
  for key, ws in pairs(W.S) do
    local gs = G.S[key] or {}
    for k = 1, math.max(#ws, #gs) do
      if encode(ws[k]) ~= encode(gs[k]) then
        differ("S", key, ws[k], gs[k])
        break
      end
    end
  end

  if #bl134 > 0 then
    local map, sub = {}, {}
    for _, b in ipairs(bl134) do
      if not map[b.d] then
        local doc = docs[b.d]
        sub[#sub + 1] = { text = doc.text:gsub("\f", "*"), org = false, searches = doc.searches }
        map[b.d] = #sub - 1
      end
    end
    local tin, tout = dir .. "/ff.json", dir .. "/ff.jsonl"
    vim.fn.writefile({ vim.json.encode({ docs = sub }) }, tin)
    local c2, log2 = emacs(tin, tout, 900)
    if c2 ~= 0 then
      problems[#problems + 1] =
        string.format("emacs failed on form-feed twins (exit %d): %s", c2, log2:sub(1, 500))
    else
      -- The twins are numbered apart; give each line its document's number.
      local back = {}
      for d, k in pairs(map) do
        back[k] = d - 1
      end
      local F = keyed(vim.fn.readfile(tout), function(l)
        local v = vim.json.decode(l)
        v[2] = back[v[2]]
        return v
      end)
      for _, b in ipairs(bl134) do
        local rest = b.key:match("^%d+(:.*)$")
        local fkey = (b.d - 1) .. rest
        local same
        if b.kind == "T" then
          same = encode(F.T[fkey]) == encode(G.T[b.key])
        elseif b.kind == "E" then
          same = same_e(b.key, F.E[fkey], G.E[b.key])
        else
          same = encode(F.S[fkey] or {}) == encode(G.S[b.key] or {})
        end
        if same then
          stats.classed = stats.classed + 1
        else
          report(
            "seed %d doc %d %s (BL-134 target)\n    text: %q\n    emacs on the * twin: %s\n    organ: %s",
            seed,
            b.d - 1,
            b.key,
            docs[b.d].text,
            encode((F[b.kind] or {})[fkey]),
            encode((G[b.kind] or {})[b.key])
          )
        end
      end
    end
  end

  -- The empty coderef: Emacs hangs unless the buffer starts with a block
  -- whose first line ends in an empty label (BL-133).
  for _, s in ipairs(solo) do
    local sin, sout = dir .. "/solo.json", dir .. "/solo.jsonl"
    vim.fn.writefile({
      vim.json.encode({ docs = { { text = s.text, org = s.org, searches = { { s = "()" } } } } }),
    }, sin)
    vim.fn.delete(sout)
    local c = emacs(sin, sout, HANG_SECONDS)
    local o = ls.doc(s.text, { org = s.org, todo_keywords = {} })
    local r = ls.search(o, "()", {})
    stats.searches = stats.searches + 1
    if c == 124 or c == 137 then
      stats.hangs = stats.hangs + 1
      if r.kind == "error" and r.message == "No match for coderef: " then
        stats.classed = stats.classed + 1
      else
        report("seed %d doc %d: () hangs Emacs; organ %s", seed, s.d, encode(r))
      end
    elseif c ~= 0 then
      problems[#problems + 1] = string.format("emacs failed on () (exit %d)", c)
    else
      local first
      for _, l in ipairs(vim.fn.readfile(sout)) do
        local w = vim.json.decode(l)
        if w[1] == "S" and w[4] == "q" then
          first = w
          break
        end
      end
      local kind = r.kind == "error" and "!!" or r.kind
      local ok = first
        and first[5] == kind
        and (kind ~= "dedicated" or (first[6] == r.row and first[7] == r.col))
        and (kind ~= "!!" or first[8] == r.message)
      local rx = first
        and not s.org
        and first[5] == "!!"
        and type(first[8]) == "string"
        and first[8]:match("^rx .*range error")
      if rx then
        stats.classed = stats.classed + 1
      elseif not ok then
        report("seed %d doc %d: () emacs %s organ %s", seed, s.d, encode(first), encode(r))
      end
    end
  end
end
vim.fn.delete(dir, "rf")

-- Every step of the search must have been reached.
for step = 1, 9 do
  if (cover[step] or 0) == 0 then
    problems[#problems + 1] = string.format("no search reached step %d", step)
  end
end

if stats.disagree > 0 then
  problems[#problems + 1] = string.format("%d unexplained", stats.disagree)
end
local steps = {}
for step = 0, 10 do
  steps[#steps + 1] = string.format("%d:%d", step, cover[step] or 0)
end
local summary = string.format(
  "%d seeds, %d documents, %d searches, %d in recorded classes, %d Emacs hangs; steps %s",
  #SEEDS,
  stats.docs,
  stats.searches,
  stats.classed,
  stats.hangs,
  table.concat(steps, " ")
)
if #problems == 0 then
  io.write("conformance link-search ok (" .. summary .. ")\n")
  os.exit(0)
end
io.write("conformance link-search: FAIL (" .. summary .. ")\n")
for _, p in ipairs(problems) do
  io.write("  " .. p .. "\n")
end
os.exit(1)
