-- The timestamp under the cursor, split into parts with their columns,
-- and the part a shift at a column changes.
--
-- Recognition is organ's: an open bracket and YYYY-MM-DD up to the first
-- close bracket of the same kind, a skip filter's brackets included, with
-- no length limit.  The part at a column follows `org-at-timestamp-p` and
-- `org-modify-ts-extra`, so a canonical stamp gets Emacs's answer at every
-- column.
--
-- Columns are 0-based byte columns.  A span is { b, e }: the Emacs points
-- before its first character and after its last; a column c (the
-- character under the cursor, Emacs point c) is in a span when
-- b <= c <= e, as `org-pos-in-match-range`.

local M = {}

local CLOSE = { ["<"] = ">", ["["] = "]" }

-- Close bracket column for the stamp opening at 1-based `s`, or nil.
local function close_of(line, s)
  local open = line:sub(s, s)
  local close = CLOSE[open]
  local depth = 0
  for i = s + 11, #line do
    local ch = line:sub(i, i)
    if ch == "\n" then
      return nil
    elseif ch == "[" then
      depth = depth + 1
    elseif ch == "]" and depth > 0 then
      depth = depth - 1
    elseif ch == close then
      return i
    end
  end
  return nil
end

local function span(b, e)
  return { b = b, e = e }
end

-- Parse the stamp whose open bracket is at 0-based column `o` and close
-- bracket at `c`.  Every span is absolute in the line.
local function parse(line, o, c)
  local p = {
    open = line:sub(o + 1, o + 1),
    close = line:sub(c + 1, c + 1),
    o = o,
    c = c,
    year = span(o + 1, o + 5),
    month = span(o + 6, o + 8),
    day = span(o + 9, o + 11),
    cookies = {},
  }
  p.y = tonumber(line:sub(o + 2, o + 5))
  p.m = tonumber(line:sub(o + 7, o + 8))
  p.d = tonumber(line:sub(o + 10, o + 11))
  local inner = line:sub(o + 12, c) -- text after the date, up to the close
  local pos = o + 11 -- column of inner's first byte
  local function take(pat)
    local caps = { inner:match("^()" .. pat .. "()") }
    if not caps[1] then
      return nil
    end
    local len = caps[#caps] - 1
    inner = inner:sub(len + 1)
    local start = pos
    pos = pos + len
    return start, caps
  end
  do
    local start, caps = take("( *)([%a\128-\255]+)")
    if start then
      local wb = start + #caps[2]
      p.weekday = span(wb, wb + #caps[3])
    end
  end
  do
    local start, caps = take("( +)(%d%d?):(%d%d)")
    if start then
      local hb = start + #caps[2]
      p.hour = span(hb, hb + #caps[3])
      p.minute = span(p.hour.e + 1, p.hour.e + 3)
      p.h, p.mi = tonumber(caps[3]), tonumber(caps[4])
      local s2, c2 = take("%-(%d%d?):(%d%d)")
      if s2 then
        p.end_hour = span(s2 + 1, s2 + 1 + #c2[2])
        p.end_minute = span(p.end_hour.e + 1, p.end_hour.e + 3)
        p.eh, p.emi = tonumber(c2[2]), tonumber(c2[3])
      end
    end
  end
  while true do
    local start, caps = take("( +)([%.%+]?%+)(%d+)([hdwmy])")
    local ck
    if start then
      local mb = start + #caps[2]
      ck = { kind = "repeater", mark = caps[3] }
      ck.number = span(mb + #caps[3], mb + #caps[3] + #caps[4])
      ck.unit = span(ck.number.e, ck.number.e + 1)
      local s2, c2 = take("/(%d+)([hdwmy])")
      if s2 then
        ck.habit = { n = tonumber(c2[2]), u = c2[3] }
      end
      local s3 = take("%[[^%]\n]*%]")
      ck.filter = s3 ~= nil
    else
      start, caps = take("( +)(%-%-?)(%d+)([hdwmy])")
      if not start then
        break
      end
      local mb = start + #caps[2]
      ck = { kind = "warning", mark = caps[3] }
      ck.number = span(mb + #caps[3], mb + #caps[3] + #caps[4])
      ck.unit = span(ck.number.e, ck.number.e + 1)
    end
    ck.b, ck.e = start, pos
    ck.n = tonumber(line:sub(ck.number.b + 1, ck.number.e))
    ck.u = line:sub(ck.unit.b + 1, ck.unit.e)
    p.cookies[#p.cookies + 1] = ck
  end
  p.tail = span(pos, c)
  return p
end

--- The stamp containing 0-based column `col` of `line`, or nil.  Stamps
--- are found left to right without overlap.
function M.find(line, col)
  local from = 1
  while true do
    local s = line:find("[<%[]%d%d%d%d%-%d%d%-%d%d", from)
    if not s then
      return nil
    end
    local e = close_of(line, s)
    if e then
      if col >= s - 1 and col <= e - 1 then
        return parse(line, s - 1, e - 1)
      end
      from = e + 1
    else
      from = s + 1
    end
  end
end

local function inside(sp, c)
  return sp ~= nil and sp.b <= c and c <= sp.e
end

-- The cookies `org-modify-ts-extra`'s regexp reaches: a plain `+N[dmwy]`
-- repeater first, then a single `-N[dmwy]` warning, each optional, from
-- the start of the part after the time.
local function editable_cookies(p)
  local rep, warn
  local i = 1
  local first = p.cookies[1]
  local base = p.minute and p.minute.e or (p.weekday and p.weekday.e)
  if p.end_minute then
    base = p.end_minute.e
  end
  if not first or first.b ~= base then
    return nil, nil
  end
  if first.kind == "repeater" and first.mark == "+" and first.u ~= "h" then
    rep = first
    if first.habit or first.filter then
      -- The regexp's repeater group stops before them, so the warning
      -- group cannot follow.
      return rep, nil
    end
    i = 2
  end
  local nxt = p.cookies[i]
  if
    nxt
    and nxt.kind == "warning"
    and nxt.mark == "-"
    and nxt.u ~= "h"
    and (i == 1 or nxt.b == p.cookies[i - 1].e)
  then
    warn = nxt
  end
  return rep, warn
end

--- The part a shift at column `col` changes: "bracket", "year",
--- "month", "day", "hour", "minute", "end_hour", "end_minute",
--- "rep_unit", "rep_number", "warn_unit", "warn_number" or "none".
--- The second value is the cookie for the cookie parts.
function M.unit(p, col)
  if col == p.o or col == p.c then
    return "bracket"
  end
  if inside(p.year, col) then
    return "year"
  elseif inside(p.month, col) then
    return "month"
  elseif inside(p.hour, col) then
    return "hour"
  elseif inside(p.minute, col) then
    return "minute"
  elseif inside(p.day, col) or inside(p.weekday, col) then
    return "day"
  end
  local base = p.minute and p.minute.e or (p.weekday and p.weekday.e)
  local first = p.cookies[1]
  if not base and first and first.b == p.day.e and first.mark:sub(1, 1) == "." then
    -- Emacs's weekday group takes the `.` of a `.+` cookie that follows
    -- the date directly.
    local dot = first.number.b - #first.mark
    if col <= dot + 1 then
      return "day"
    end
    return "none"
  end
  if not base or col <= base then
    return "day"
  end
  if inside(p.end_hour, col) then
    return "end_hour"
  elseif inside(p.end_minute, col) then
    return "end_minute"
  end
  local rep, warn = editable_cookies(p)
  if rep and inside(rep.unit, col) then
    return "rep_unit", rep
  elseif rep and inside(rep.number, col) then
    return "rep_number", rep
  elseif warn and inside(warn.unit, col) then
    return "warn_unit", warn
  elseif warn and inside(warn.number, col) then
    return "warn_number", warn
  end
  return "none"
end

return M
