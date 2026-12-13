-- A port of Org's `org-link-search': the search behind internal links
-- (`[[*H]]', `[[#id]]', `[[(ref)]]', `[[text]]') and a file link's
-- `::search' option, over a snapshot of a buffer's text.
--
-- ls.doc(text, { org = bool, todo_keywords = { ... } }) -> doc
-- ls.search(doc, s, { avoid = offset, must_match = "query-to-create" | true | false })
--   -> { kind = "dedicated" | "fuzzy", row, col }
--    | { kind = "occur", regexp, org }
--    | { kind = "create", title, message }
--    | { kind = "error", message }
-- ls.create_edit(doc, title) -> { text, row }
--
-- Rows are 0-based; columns and `avoid' are character offsets (within
-- the row, and from the text's start).  Matching follows Emacs: words
-- compare case-insensitively by the case table's canonical form and,
-- where org compares words, by `upcase' with special casing.

local chars = require("organ.elisp.chars")
local V = require("organ.elisp.value")
local syntax = require("organ.elisp.syntax")

local M = {}

local NL, SP, TAB = 10, 32, 9

-- Text

-- Code points of `s'; an invalid byte becomes Emacs's raw-byte character.
local function decode(s)
  local out, i, n = {}, 1, #s
  while i <= n do
    local b = s:byte(i)
    if b < 0x80 then
      out[#out + 1] = b
      i = i + 1
    else
      local cp, j = V.utf8_next(s, i)
      if cp then
        out[#out + 1] = cp
        i = j
      else
        out[#out + 1] = 0x3FFF00 + b
        i = i + 1
      end
    end
  end
  return out
end

local function encode(cps, i, j)
  local out = {}
  for k = i, j do
    local c = cps[k]
    if c >= 0x3FFF00 then
      out[#out + 1] = string.char(c - 0x3FFF00)
    else
      out[#out + 1] = V.utf8_char(c)
    end
  end
  return table.concat(out)
end

-- Matcher over constructed regexps
--
-- A pattern is a tree of nodes; `compile' turns it into a function of
-- (pos, caps) with Emacs's backtracking order.  Positions are 0-based
-- offsets into the code point array `T' (T[pos + 1] is the character
-- at pos).

local function canon(c)
  return chars.canon(c)
end

local function compile(T, node, nxt)
  local kind = node[1]
  local len = #T
  if kind == "lit" then
    local cps, fold = node[2], node[3]
    local n = #cps
    local want = {}
    for i = 1, n do
      want[i] = fold and canon(cps[i]) or cps[i]
    end
    return function(pos, caps)
      if pos + n > len then
        return nil
      end
      for i = 1, n do
        local c = T[pos + i]
        if (fold and canon(c) or c) ~= want[i] then
          return nil
        end
      end
      return nxt(pos + n, caps)
    end
  elseif kind == "rep" then
    -- { "rep", pred, min, max (nil: unbounded), greedy }
    local pred, min, max, greedy = node[2], node[3], node[4], node[5]
    return function(pos, caps)
      local m = 0
      while pos + m < len and (not max or m < max) and pred(T[pos + m + 1]) do
        m = m + 1
      end
      if m < min then
        return nil
      end
      if greedy then
        for i = m, min, -1 do
          local r = nxt(pos + i, caps)
          if r then
            return r
          end
        end
      else
        for i = min, m do
          local r = nxt(pos + i, caps)
          if r then
            return r
          end
        end
      end
      return nil
    end
  elseif kind == "plus" then
    -- One or more of a sub-pattern that never matches empty, greedy.
    local loop
    local inner = compile(T, node[2], function(pos, caps)
      return loop(pos, caps)
    end)
    loop = function(pos, caps)
      return inner(pos, caps) or nxt(pos, caps)
    end
    return inner
  elseif kind == "seq" then
    local f = nxt
    for i = #node, 2, -1 do
      f = compile(T, node[i], f)
    end
    return f
  elseif kind == "opt" then
    local sub = compile(T, node[2], nxt)
    if node[3] then
      return function(pos, caps)
        return sub(pos, caps) or nxt(pos, caps)
      end
    end
    return function(pos, caps)
      return nxt(pos, caps) or sub(pos, caps)
    end
  elseif kind == "alt" then
    local subs = {}
    for i = 2, #node do
      subs[#subs + 1] = compile(T, node[i], nxt)
    end
    return function(pos, caps)
      for _, f in ipairs(subs) do
        local r = f(pos, caps)
        if r then
          return r
        end
      end
      return nil
    end
  elseif kind == "grp" then
    local n = node[2]
    local key = "s" .. n
    local inner = compile(T, node[3], function(pos, caps)
      local c = setmetatable({ [n] = { caps[key], pos } }, { __index = caps })
      return nxt(pos, c)
    end)
    return function(pos, caps)
      return inner(pos, setmetatable({ [key] = pos }, { __index = caps }))
    end
  elseif kind == "bol" then
    return function(pos, caps)
      if pos == 0 or T[pos] == NL then
        return nxt(pos, caps)
      end
      return nil
    end
  elseif kind == "eol" then
    return function(pos, caps)
      if pos == len or T[pos + 1] == NL then
        return nxt(pos, caps)
      end
      return nil
    end
  end
  error("link_search: bad pattern node " .. tostring(kind))
end

local function finish(pos, caps)
  return { e = pos, caps = caps }
end

local cache = setmetatable({}, { __mode = "k" })

local function compiled(T, node)
  local c = cache[node]
  if c and c.T == T then
    return c.f
  end
  local f = compile(T, node, finish)
  cache[node] = { T = T, f = f }
  return f
end

-- First match of `node' starting at an offset in [from, to]: start,
-- end and captures, or nil.
local function search(T, node, from, to)
  local f = compiled(T, node)
  to = to or #T
  for p = from, to do
    local r = f(p, {})
    if r then
      r.s = p
      return r
    end
  end
  return nil
end

-- Whether `node' matches starting exactly at `pos'.
local function looking_at(T, node, pos)
  local r = compiled(T, node)(pos, {})
  if r then
    r.s = pos
  end
  return r
end

local function is_blank(c)
  return c == SP or c == TAB
end
local function is_blank_nl(c)
  return c == SP or c == TAB or c == NL
end
local function not_nl(c)
  return c ~= NL
end
local function cp_eq(x)
  return function(c)
    return c == x
  end
end

local function lit(s, fold)
  return { "lit", decode(s), fold }
end

-- Word lists and strings

--- `split-string' with its default separators.
function M.words(s)
  local out = {}
  for w in s:gmatch("[^ \f\t\n\r\v]+") do
    out[#out + 1] = w
  end
  return out
end

--- `org-link--normalize-string' without context: statistics cookies
--- become a space, runs of spaces and tabs one space, then trimmed.
function M.normalize(s)
  local out, i, n = {}, 1, #s
  while i <= n do
    local done = false
    if s:sub(i, i) == "[" then
      local j = i + 1
      while j <= n and s:sub(j, j):match("%d") do
        j = j + 1
      end
      local c = s:sub(j, j)
      if c == "%" and s:sub(j + 1, j + 1) == "]" then
        out[#out + 1] = " "
        i, done = j + 2, true
      elseif c == "/" then
        local k = j + 1
        while k <= n and s:sub(k, k):match("%d") do
          k = k + 1
        end
        if s:sub(k, k) == "]" then
          out[#out + 1] = " "
          i, done = k + 1, true
        end
      end
    end
    if not done then
      out[#out + 1] = s:sub(i, i)
      i = i + 1
    end
  end
  local r = table.concat(out):gsub("[ \t]+", " ")
  return (r:gsub("^[ \t\n\r]+", ""):gsub("[ \t\n\r]+$", ""))
end

--- Emacs's string `upcase', special casing included.
function M.upcase(s)
  local out = {}
  for _, c in ipairs(decode(s)) do
    if c >= 0x3FFF00 then
      out[#out + 1] = string.char(c - 0x3FFF00)
    else
      out[#out + 1] = chars.case_special("upcase", c) or V.utf8_char(chars.case_char("upcase", c))
    end
  end
  return table.concat(out)
end

local function upcased_words(ws)
  local out = {}
  for i, w in ipairs(ws) do
    out[i] = M.upcase(w)
  end
  return out
end

local function same_words(a, b)
  if #a ~= #b then
    return false
  end
  for i = 1, #a do
    if a[i] ~= b[i] then
      return false
    end
  end
  return true
end

-- The words of `ws' as literals joined by one or more characters of
-- `sep'.
local function joined(ws, sep, fold)
  local node = { "seq" }
  for i, w in ipairs(ws) do
    if i > 1 then
      node[#node + 1] = { "rep", sep, 1, nil, true }
    end
    node[#node + 1] = lit(w, fold)
  end
  return node
end

-- Headings (`org-get-heading t t t t')

local PRIORITY = {
  "alt",
  {
    "rep",
    function(c)
      return c >= 65 and c <= 90
    end,
    1,
    1,
    true,
  },
  {
    "rep",
    function(c)
      return c >= 48 and c <= 57
    end,
    1,
    1,
    true,
  },
  {
    "seq",
    {
      "rep",
      function(c)
        return c >= 49 and c <= 53
      end,
      1,
      1,
      true,
    },
    {
      "rep",
      function(c)
        return c >= 48 and c <= 57
      end,
      1,
      1,
      true,
    },
  },
  {
    "seq",
    { "rep", cp_eq(54), 1, 1, true },
    {
      "rep",
      function(c)
        return c >= 48 and c <= 52
      end,
      1,
      1,
      true,
    },
  },
}

local function tag_char(c)
  return c == 95 or c == 64 or c == 35 or c == 37 or c == 58 or chars.alnum(c)
end

local function heading_pattern(keywords)
  local kws = { "alt" }
  for _, k in ipairs(keywords) do
    kws[#kws + 1] = lit(k, false)
  end
  local node = {
    "seq",
    { "bol" },
    { "rep", cp_eq(42), 1, nil, true },
  }
  if #keywords > 0 then
    node[#node + 1] = { "opt", { "seq", { "rep", cp_eq(SP), 1, nil, true }, kws }, true }
  end
  node[#node + 1] = {
    "opt",
    { "seq", { "rep", cp_eq(SP), 1, nil, true }, lit("[#", false), PRIORITY, lit("]", false) },
    true,
  }
  node[#node + 1] = {
    "opt",
    { "seq", { "rep", cp_eq(SP), 1, nil, true }, { "grp", 4, { "rep", not_nl, 0, nil, false } } },
    false,
  }
  node[#node + 1] = {
    "opt",
    {
      "seq",
      { "rep", is_blank, 1, nil, true },
      lit(":", false),
      { "rep", tag_char, 1, nil, true },
      lit(":", false),
    },
    true,
  }
  node[#node + 1] = { "rep", is_blank, 0, nil, true }
  node[#node + 1] = { "eol" }
  return node
end

-- Facts from the grammar

local NAME_KEYS = {
  NAME = true,
  DATA = true,
  LABEL = true,
  RESNAME = true,
  SOURCE = true,
  SRCNAME = true,
  TBLNAME = true,
}

local BLOCKS = { src_block = true, example_block = true }

local ELEMENTS = {
  paragraph = true,
  table = true,
  src_block = true,
  example_block = true,
  export_block = true,
  greater_block = true,
  dynamic_block = true,
  verse_block = true,
  comment_block = true,
  latex_environment = true,
  list = true,
  list_item = true,
  drawer = true,
  property_drawer = true,
  keyword = true,
  affiliated_keyword = true,
  comment = true,
  fixed_width = true,
  horizontal_rule = true,
  diary_sexp = true,
  footnote_definition = true,
  clock = true,
  planning = true,
  headline_line = true,
  inlinetask = true,
}

local function trim_blank(s)
  return (s:gsub("^[ \t]+", ""):gsub("[ \t]+$", ""))
end

local function not_ws(c)
  return c ~= NL and syntax.lookup("org", c) % 256 ~= 0
end

local SRC_BEGIN = {
  "seq",
  { "bol" },
  { "rep", is_blank, 0, nil, true },
  lit("#+BEGIN_SRC", true),
  { "opt", { "seq", { "rep", cp_eq(SP), 1, nil, true }, { "rep", not_ws, 1, nil, true } }, true },
  {
    "opt",
    {
      "grp",
      2,
      {
        "plus",
        {
          "seq",
          { "rep", cp_eq(SP), 1, nil, true },
          {
            "alt",
            {
              "seq",
              lit("-", false),
              {
                "alt",
                { "seq", lit('l "', true), { "rep", not_nl, 1, nil, true }, lit('"', false) },
                {
                  "rep",
                  function(c)
                    return c == 105 or c == 107 or c == 114 or c == 73 or c == 75 or c == 82
                  end,
                  1,
                  1,
                  true,
                },
              },
            },
            {
              "seq",
              {
                "rep",
                function(c)
                  return c == 45 or c == 43
                end,
                1,
                1,
                true,
              },
              lit("n", true),
              {
                "opt",
                {
                  "seq",
                  { "rep", cp_eq(SP), 0, nil, true },
                  {
                    "rep",
                    function(c)
                      return c >= 48 and c <= 57
                    end,
                    1,
                    nil,
                    true,
                  },
                },
                true,
              },
            },
          },
        },
      },
    },
    true,
  },
  { "rep", not_nl, 0, nil, true },
  { "rep", is_blank, 0, nil, true },
  { "eol" },
}

local EXAMPLE_BEGIN = {
  "seq",
  { "bol" },
  { "rep", is_blank, 0, nil, true },
  lit("#+BEGIN_EXAMPLE", true),
  {
    "opt",
    { "seq", { "rep", cp_eq(SP), 1, nil, true }, { "grp", 2, { "rep", not_nl, 0, nil, true } } },
    true,
  },
}

-- `:label-fmt' as org-element reads it: `-l +"fmt"' in the block's
-- switches, case-insensitively.  For a src block the switches are only
-- those right after the language; for an example block, the rest of the
-- line.
local function label_fmt(begin_line, kind)
  local T = decode(begin_line)
  local r = looking_at(T, kind == "src_block" and SRC_BEGIN or EXAMPLE_BEGIN, 0)
  local g = r and r.caps[2]
  if not g then
    return nil
  end
  return encode(T, g[1] + 1, g[2]):match('%-[lL] +"([^"\n]+)"')
end

-- org-element orphans affiliated keywords followed by a blank line, a
-- comment, a clock line or a heading.
local function orphaning(line)
  return line == nil
    or line:match("^[ \t]*$") ~= nil
    or line:match("^[ \t]*#[ ]") ~= nil
    or line:match("^[ \t]*#$") ~= nil
    or line:lower():match("^[ \t]*clock:") ~= nil
    or line:match("^%*+ ") ~= nil
end

local function facts(doc)
  local ok, parser = pcall(vim.treesitter.get_string_parser, doc.text, "org")
  local rows, targets = {}, {}
  doc.rows_el, doc.targets = rows, targets
  if not ok or not parser then
    return
  end
  parser:parse(true)
  local text = doc.text

  local function node_text(n)
    local _, _, sb = n:start()
    local _, _, eb = n:end_()
    return text:sub(sb + 1, eb)
  end

  local function last_row(n)
    local sr, _, er, ec = n:range()
    if ec == 0 and er > sr then
      return er - 1
    end
    return er
  end

  local function record_of(n)
    local rec = {}
    if BLOCKS[n:type()] then
      local first = node_text(n):match("^[^\n]*") or ""
      rec.block = true
      rec.label_fmt = label_fmt(first, n:type())
    end
    return rec
  end

  local records = {}
  local function rec_for(n)
    local id = n:id()
    if not records[id] then
      records[id] = record_of(n)
    end
    return records[id]
  end

  local function assign(n, rec)
    local sr = n:range()
    for r = sr, last_row(n) do
      rows[r] = rec
    end
  end

  local function walk(n)
    if ELEMENTS[n:type()] and n:type() ~= "affiliated_keyword" then
      assign(n, rec_for(n))
    end
    local kids = {}
    for c in n:iter_children() do
      if c:named() then
        kids[#kids + 1] = c
      end
    end
    for _, c in ipairs(kids) do
      walk(c)
    end
    -- Affiliated keywords attach to the element that starts on the row
    -- after the run.
    local i = 1
    while i <= #kids do
      if kids[i]:type() == "affiliated_keyword" then
        local j = i
        while j + 1 <= #kids and kids[j + 1]:type() == "affiliated_keyword" do
          j = j + 1
        end
        local nxt = kids[j + 1]
        local target
        local after = last_row(kids[j]) + 1
        if
          nxt
          and ELEMENTS[nxt:type()]
          and (nxt:range()) == after
          and not orphaning(doc.byte_rows[after + 1])
        then
          target = rec_for(nxt)
        end
        for k = i, j do
          local kw = kids[k]
          if target then
            local key
            for c in kw:iter_children() do
              if c:type() == "directive_name" then
                key = node_text(c):upper()
              end
            end
            if key and NAME_KEYS[key] then
              local value = ""
              for c in kw:iter_children() do
                if c:type() == "directive_value" then
                  value = trim_blank(node_text(c))
                end
              end
              target.name = value
            end
            assign(kw, target)
          else
            assign(kw, {})
          end
        end
        i = j + 1
      else
        i = i + 1
      end
    end
  end

  local tree = parser:parse()[1]
  if tree then
    walk(tree:root())
  end

  for _, child in pairs(parser:children()) do
    if child:lang() == "org_inline" then
      child:for_each_tree(function(t)
        local function tw(n)
          if n:type() == "target" then
            local sr, sc, er, ec = n:range()
            targets[#targets + 1] = { s = doc.offset(sr, sc), e = doc.offset(er, ec) }
          end
          for c in n:iter_children() do
            if c:named() then
              tw(c)
            end
          end
        end
        tw(t:root())
      end)
    end
  end
  table.sort(targets, function(a, b)
    return a.s < b.s
  end)
end

-- Snapshot

--- A snapshot of `text'.  `opts.org' (the buffer is in Org mode) and
--- `opts.todo_keywords' (every TODO keyword, in order) are the caller's.
--- The grammar facts are read when a search first needs them.
function M.doc(text, opts)
  opts = opts or {}
  local T = decode(text)
  local starts = { 0 }
  for i, c in ipairs(T) do
    if c == NL then
      starts[#starts + 1] = i
    end
  end
  local byte_rows = vim.split(text, "\n", { plain = true })
  local doc = {
    text = text,
    byte_rows = byte_rows,
    T = T,
    starts = starts,
    org = opts.org ~= false,
    todo_keywords = opts.todo_keywords or {},
  }
  local char_of = {}
  -- Character offset of (row, byte column).
  function doc.offset(row, bcol)
    local map = char_of[row]
    if not map then
      map = {}
      local s = byte_rows[row + 1] or ""
      local i, k = 1, 0
      while i <= #s do
        map[i - 1] = k
        local w = 1
        if s:byte(i) >= 0x80 then
          local _, j = V.utf8_next(s, i)
          w = j and (j - i) or 1
        end
        i = i + w
        k = k + 1
      end
      map[#s] = k
      char_of[row] = map
    end
    return (starts[row + 1] or #T) + (map[bcol] or 0)
  end
  return doc
end

local function row_of(doc, pos)
  local starts = doc.starts
  local lo, hi = 1, #starts
  while lo < hi do
    local mid = math.floor((lo + hi + 1) / 2)
    if starts[mid] <= pos then
      lo = mid
    else
      hi = mid - 1
    end
  end
  return lo - 1
end

local function point(doc, kind, pos)
  local row = row_of(doc, pos)
  return { kind = kind, row = row, col = pos - doc.starts[row + 1] }
end

local function row_start(doc, row)
  return doc.starts[row + 1]
end

local function row_end(doc, row)
  local nxt = doc.starts[row + 2]
  return nxt and nxt - 1 or #doc.T
end

local function nrows(doc)
  return #doc.starts
end

-- The grammar facts are parsed on first use: a `*H' or `#id' search, or
-- one in a non-Org buffer past steps 2 to 5, never needs them.
local function ensure_facts(doc)
  if not doc.rows_el then
    facts(doc)
  end
end

local function element_at(doc, row)
  ensure_facts(doc)
  return doc.rows_el[row] or {}
end

local function in_target(doc, pos)
  ensure_facts(doc)
  for _, t in ipairs(doc.targets) do
    if t.s > pos then
      break
    end
    if pos < t.e then
      return t
    end
  end
  return nil
end

-- Step 1: custom IDs

local function heading_row_p(doc, row)
  local T, s = doc.T, row_start(doc, row)
  if doc.org then
    local i = s
    while T[i + 1] == 42 do
      i = i + 1
    end
    return i > s and T[i + 1] == SP
  end
  local c = T[s + 1]
  return c == 42 or c == 12
end

local function comment_row_p(doc, row)
  local T, i, e = doc.T, row_start(doc, row), row_end(doc, row)
  while i < e and is_blank(T[i + 1]) do
    i = i + 1
  end
  return T[i + 1] == 35 and (i + 1 == e or T[i + 2] == SP)
end

local function whitespace_class(c)
  local syn = syntax.lookup("org", c)
  return syn % 256 == 0
end

local DRAWER_OPEN = {
  "seq",
  { "bol" },
  { "rep", is_blank, 0, nil, true },
  lit(":PROPERTIES:", true),
  { "rep", is_blank, 0, nil, true },
  { "eol" },
}
local DRAWER_END = {
  "seq",
  { "bol" },
  { "rep", is_blank, 0, nil, true },
  lit(":END:", true),
  { "rep", is_blank, 0, nil, true },
  { "eol" },
}
local DRAWER_LINE = {
  "seq",
  { "bol" },
  { "rep", is_blank, 0, nil, true },
  lit(":", false),
  {
    "rep",
    function(c)
      return c ~= NL and not whitespace_class(c)
    end,
    1,
    nil,
    true,
  },
  lit(":", false),
  { "opt", { "seq", { "rep", is_blank, 1, 1, true }, { "rep", not_nl, 0, nil, true } }, true },
  { "rep", is_blank, 0, nil, true },
  { "eol" },
}

-- The rows of the property block (`org-get-property-block') of the
-- entry holding `row': first and last body rows, or nil.
local function property_block(doc, row)
  local head
  for r = row, 0, -1 do
    if heading_row_p(doc, r) then
      head = r
      break
    end
  end
  local r
  if not head then
    r = 0
    while r < nrows(doc) and comment_row_p(doc, r) and r < nrows(doc) - 1 do
      r = r + 1
    end
  else
    r = head + 1
    if r < nrows(doc) then
      local T, i = doc.T, row_start(doc, r)
      while is_blank(T[i + 1]) do
        i = i + 1
      end
      for _, kw in ipairs({ "CLOSED", "DEADLINE", "SCHEDULED" }) do
        if looking_at(T, lit(kw .. ":", true), i) then
          r = r + 1
          break
        end
      end
    end
  end
  if r >= nrows(doc) or not looking_at(doc.T, DRAWER_OPEN, row_start(doc, r)) then
    return nil
  end
  for k = r + 1, nrows(doc) - 1 do
    if row_start(doc, k) > #doc.T then
      break
    end
    if looking_at(doc.T, DRAWER_END, row_start(doc, k)) then
      return r + 1, k - 1, head
    end
    if not looking_at(doc.T, DRAWER_LINE, row_start(doc, k)) then
      return nil
    end
  end
  return nil
end

local function custom_id(doc, id)
  local node = {
    "seq",
    { "bol" },
    { "rep", is_blank, 0, nil, true },
    lit(":CUSTOM_ID:", true),
    { "rep", is_blank, 1, nil, true },
    lit(id, true),
    { "rep", is_blank, 0, nil, true },
    { "eol" },
  }
  for row = 0, nrows(doc) - 1 do
    local s = row_start(doc, row)
    if s <= #doc.T and looking_at(doc.T, node, s) then
      local first, last, head = property_block(doc, row)
      if first and row >= first and row <= last then
        return { kind = "dedicated", row = head or 0, col = 0, step = 1 }
      end
    end
  end
  return { kind = "error", message = "No match for custom ID: " .. id, step = 1 }
end

-- Step 2: coderefs

local function coderef(doc, s, c)
  local ws = M.words(s)
  -- `s-single-re' without its first and last character: the leading
  -- "(" of the first word and the trailing ")" of the last.
  local toks = {}
  for i, w in ipairs(ws) do
    if i == 1 then
      w = w:sub(2)
    end
    if i == #ws then
      w = w:sub(1, -2)
    end
    if i > 1 then
      toks[#toks + 1] = { "rep", is_blank, 1, nil, true }
    end
    if w ~= "" then
      toks[#toks + 1] = lit(w, true)
    end
  end
  local fmt_cache = {}
  local T = doc.T
  -- `.*?' then `\([ \t]*\(F\)[ \t]*\)$' from the row's start: the
  -- start of group 2, or nil.  Scanned in one pass: a run of blanks is
  -- tried once, at its first position, with the greedy `[ \t]*' giving
  -- back from the run's end.
  local function coderef_at(row, F)
    local s, e = row_start(doc, row), row_end(doc, row)
    local n = #F
    local function lit_at(q)
      if q + n > e then
        return false
      end
      for i = 1, n do
        if canon(T[q + i]) ~= F[i] then
          return false
        end
      end
      local k = q + n
      while k < e and is_blank(T[k + 1]) do
        k = k + 1
      end
      return k == e
    end
    local p = s
    while p <= e do
      if p < e and is_blank(T[p + 1]) then
        local r = p
        while r < e and is_blank(T[r + 1]) do
          r = r + 1
        end
        for q = r, p, -1 do
          if lit_at(q) then
            return q
          end
        end
        p = r
      else
        if lit_at(p) then
          return p
        end
        p = p + 1
      end
    end
    return nil
  end
  local function accepted(row)
    local el = element_at(doc, row)
    if not el.block then
      return nil
    end
    local fmt = el.label_fmt or "(ref:%s)"
    local F = fmt_cache[fmt]
    if not F then
      local text = fmt:gsub("%%[sS]", function()
        return c
      end)
      F = {}
      for i, cp in ipairs(decode(text)) do
        F[i] = canon(cp)
      end
      fmt_cache[fmt] = F
    end
    local q = coderef_at(row, F)
    if q then
      return { kind = "dedicated", row = row, col = q - row_start(doc, row), step = 2 }
    end
    return nil
  end
  if #toks == 0 then
    return accepted(0) or { kind = "error", message = "No match for coderef: " .. c, step = 2 }
  end
  local node = { "seq", unpack(toks) }
  local from = 0
  while from <= #doc.T do
    local m = search(doc.T, node, from)
    if not m then
      break
    end
    local hit = accepted(row_of(doc, m.e))
    if hit then
      return hit
    end
    from = m.e > m.s and m.e or m.e + 1
  end
  return { kind = "error", message = "No match for coderef: " .. c, step = 2 }
end

-- Steps 4 to 9

local function find_target(doc, ws)
  local node = { "seq", lit("<<", false), joined(ws, is_blank_nl, true), lit(">>", false) }
  local from = 0
  while true do
    local m = search(doc.T, node, from)
    if not m then
      return nil
    end
    local t = in_target(doc, m.e - 1)
    if t then
      local r = point(doc, "dedicated", t.s)
      r.step = 4
      return r
    end
    from = m.e - 1
  end
end

local function find_name(doc, ws)
  local node = {
    "seq",
    { "bol" },
    { "rep", is_blank, 0, nil, true },
    lit("#+NAME:", true),
    { "rep", cp_eq(SP), 1, nil, true },
    joined(ws, is_blank, true),
    { "rep", is_blank, 0, nil, true },
    { "eol" },
  }
  local want = upcased_words(ws)
  for row = 0, nrows(doc) - 1 do
    local s = row_start(doc, row)
    if s <= #doc.T and looking_at(doc.T, node, s) then
      local name = element_at(doc, row).name
      if name and same_words(upcased_words(M.words(name)), want) then
        return { kind = "dedicated", row = row, col = 0, step = 5 }
      end
    end
  end
  return nil
end

--- The heading text of `line' as `(org-get-heading t t t t)' reads it,
--- or nil when it is no heading.
function M.heading_text(line, keywords)
  local T = decode(line)
  local r = looking_at(T, heading_pattern(keywords or {}), 0)
  if not r then
    return nil
  end
  local g = r.caps[4]
  local title = g and encode(T, g[1] + 1, g[2]) or ""
  return (title:gsub("^COMMENT[ \t]+", ""))
end

-- Whether `row' matches `^\*+ .*W1.+W2...' case-insensitively.  The
-- regexp only filters, so the earliest occurrence of each word, each at
-- least one character after the previous one, decides it in one pass
-- (Emacs's backtracking takes exponential time on long headings).
local function prefilter(doc, row, words)
  local T = doc.T
  local s, e = row_start(doc, row), row_end(doc, row)
  local i = s
  while i < e and T[i + 1] == 42 do
    i = i + 1
  end
  if i == s or T[i + 1] ~= SP then
    return false
  end
  local from = i + 1
  for k, w in ipairs(words) do
    local n, found = #w, nil
    for q = from, e - n do
      local ok = true
      for x = 1, n do
        if canon(T[q + x]) ~= w[x] then
          ok = false
          break
        end
      end
      if ok then
        found = q
        break
      end
    end
    if not found then
      return false
    end
    from = found + n + (k < #words and 1 or 0)
  end
  return true
end

local function find_heading(doc, ws)
  local pre = {}
  for i, w in ipairs(ws) do
    pre[i] = {}
    for x, cp in ipairs(decode(w)) do
      pre[i][x] = canon(cp)
    end
  end
  local want = upcased_words(ws)
  local hp = heading_pattern(doc.todo_keywords)
  for row = 0, nrows(doc) - 1 do
    local s = row_start(doc, row)
    if s < #doc.T and doc.T[s + 1] == 42 and prefilter(doc, row, pre) then
      local r = looking_at(doc.T, hp, s)
      local title = ""
      if r and r.caps[4] then
        title = encode(doc.T, r.caps[4][1] + 1, r.caps[4][2])
      end
      title = title:gsub("^COMMENT[ \t]+", "")
      if same_words(upcased_words(M.words(M.normalize(title))), want) then
        return { kind = "dedicated", row = row, col = 0, step = 6 }
      end
    end
  end
  return nil
end

local function text_search(doc, ws, avoid)
  local node = joined(ws, is_blank_nl, true)
  local from = 0
  while from <= #doc.T do
    local m = search(doc.T, node, from)
    if not m then
      return nil
    end
    if not (avoid and m.s <= avoid and m.e > avoid) then
      local r = point(doc, "fuzzy", m.s)
      r.step = 9
      return r
    end
    from = m.e > m.s and m.e or m.e + 1
  end
  return nil
end

--- Search `s' in `doc' as `org-link-search' does (see the header).
function M.search(doc, s, opts)
  opts = opts or {}
  local must = opts.must_match
  if must == nil then
    must = "query-to-create"
  end
  s = s:gsub("[ \t]*\n[ \t]*", " ")
  if not s:find("[^ \r\t\n]") then
    return { kind = "error", message = ('Invalid search string "%s"'):format(s), step = 0 }
  end
  local n = s
  local starred = n:sub(1, 1) == "*"
  local ws = M.words(starred and n:sub(2) or n)
  local fuzzy = "No match for fuzzy expression: " .. n
  if n:sub(1, 1) == "#" then
    return custom_id(doc, n:sub(2))
  end
  if #n >= 2 and n:sub(1, 1) == "(" and n:sub(-1) == ")" then
    return coderef(doc, s, n:sub(2, -2))
  end
  if #n >= 2 and n:sub(1, 1) == "/" and n:sub(-1) == "/" then
    return { kind = "occur", regexp = n:sub(2, -2), org = doc.org, step = 3 }
  end
  if not starred then
    local r = find_target(doc, ws) or find_name(doc, ws)
    if r then
      return r
    end
  end
  if doc.org then
    local r = find_heading(doc, ws)
    if r then
      return r
    end
    if must == "query-to-create" then
      return { kind = "create", title = starred and n:sub(2) or n, message = fuzzy, step = 7 }
    end
    if starred or must then
      return { kind = "error", message = fuzzy, step = 8 }
    end
  end
  return text_search(doc, ws, opts.avoid) or { kind = "error", message = fuzzy, step = 10 }
end

--- The target object holding character offset `pos', as { s, e }.
function M.target_at(doc, pos)
  return in_target(doc, pos)
end

--- What `org-element-at-point' gives at `row': { block, label_fmt, name }.
function M.element_at(doc, row)
  return element_at(doc, row)
end

-- Creating a heading (`org-insert-heading nil t 1' at the end)

local function blank_line_p(line)
  return line:match("^[ \t]*$") ~= nil
end

--- The text after Emacs's query-to-create adds `* title' at the end of
--- `doc', and the row of the new heading.
function M.create_edit(doc, title)
  local text = doc.text
  if text ~= "" and text:sub(-1) ~= "\n" then
    text = text .. "\n"
  end
  local lines = vim.split(text, "\n", { plain = true })
  -- `lines' ends with the empty piece after the final newline.
  local last_text = #lines - 1
  local head
  for i = last_text, 1, -1 do
    if lines[i]:match("^%*+ ") then
      head = i
      break
    end
  end
  local blank = false
  if head then
    if head > 1 then
      blank = blank_line_p(lines[head - 1])
    else
      blank = last_text >= 1 and blank_line_p(lines[last_text])
    end
  end
  if not (blank and last_text >= 1 and blank_line_p(lines[last_text])) and text ~= "" then
    -- `org-N-empty-lines-before-current': drop everything after the
    -- last line holding text other than " \r\t\n", keeping that line,
    -- or the first line when there is none.
    local body = text:sub(1, -2)
    local keep
    for i = #body, 1, -1 do
      if not body:sub(i, i):match("[ \r\t\n]") then
        keep = i
        break
      end
    end
    local cut
    if keep then
      cut = body:find("\n", keep) or (#body + 1)
    else
      cut = body:find("\n") or (#body + 1)
    end
    text = body:sub(1, cut - 1) .. "\n"
    if blank then
      text = text .. "\n"
    end
  end
  local row = select(2, text:gsub("\n", ""))
  if text == "" then
    row = 0
  end
  return { text = text .. "* " .. title .. "\n", row = row }
end

return M
