-- shift gate: a differential fuzz of timestamp shifting against Emacs's
-- `org-timestamp-change` (see NORMALIZE.md).  Canonical stamps must give
-- Emacs's line and cursor except in the classes below, each an inventory
-- ID; every other stamp must keep organ's invariants.

local root = vim.fn.getcwd()
dofile(root .. "/tests/_bootstrap.lua")

local at = require("organ.timestamp_at")
local shift = require("organ.timestamp_shift")

local SEEDS = { 1, 2, 3, 4, 5 }
local STAMPS = 160
local ZONES = { "UTC", "America/New_York" }
local COMBOS = {
  { 1, false },
  { -1, false },
  { 1, true },
  { -1, true },
  { 2, true },
  { 3, true },
  { -3, true },
  { 12, true },
  { 60, true },
  { 119, true },
  { 120, true },
  { -120, true },
}

-- Each class is an inventory ID; the gate accepts a class only while
-- ids.tsv rules that ID in a way that allows a difference.
local CLASSES = {
  ["TD-83"] = true,
  ["TD-121"] = true,
  ["TD-119"] = true,
  ["TD-120"] = true,
  ["TD-122"] = true,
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

-- English weekday of a proleptic Gregorian date, any year.
local function weekday(y, m, d)
  local t = { 0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4 }
  if m < 3 then
    y = y - 1
  end
  local w = (y + math.floor(y / 4) - math.floor(y / 100) + math.floor(y / 400) + t[m] + d) % 7
  return ({ "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" })[w + 1]
end

-- Seconds of a wall time: mktime's where it can represent the date,
-- else (before 1900 on macOS) from the zone's history.
local function wall_seconds(y, m, d, h, mi, zoneless)
  local t = not zoneless and os.time({ year = y, month = m, day = d, hour = h, min = mi, sec = 0 })
  if t and t ~= -1 then
    return t
  end
  if not zoneless then
    local tz = require("organ.elisp.tz")
    local z = tz.local_zone()
    local w = wall_seconds(y, m, d, h, mi, true)
    return w - tz.at(z, w - tz.at(z, w))
  end
  local yy = m <= 2 and y - 1 or y
  local era = math.floor(yy / 400)
  local yoe = yy - era * 400
  local doy = math.floor((153 * (m + (m > 2 and -3 or 9)) + 2) / 5) + d - 1
  local days = era * 146097 + yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy - 719468
  return days * 86400 + h * 3600 + mi * 60, true
end

local function days_in_month(y, m)
  if m == 2 then
    local leap = (y % 4 == 0 and y % 100 ~= 0) or y % 400 == 0
    return leap and 29 or 28
  end
  if m == 4 or m == 6 or m == 9 or m == 11 then
    return 30
  end
  return 31
end

local UNITS = { "h", "d", "w", "m", "y" }
local DST_DATES = {
  { 2026, 3, 7 },
  { 2026, 3, 8 },
  { 2026, 3, 9 },
  { 2026, 10, 31 },
  { 2026, 11, 2 },
}

-- One stamp: its text and whether it is canonical (NORMALIZE.md).
local function gen_stamp(int, open)
  local canonical = true
  local y, m, d
  local r = int(1, 10)
  if r <= 2 then
    local dd = DST_DATES[int(1, #DST_DATES)]
    y, m, d = dd[1], dd[2], dd[3]
  else
    -- Now and then a year before 1900, which mktime cannot represent on
    -- macOS (from 1885: New York kept one offset from then to 1918).
    y, m = int(1, 25) == 1 and int(1885, 1899) or int(2020, 2030), int(1, 12)
    d = r <= 5 and days_in_month(y, m) - int(0, 3) or int(1, days_in_month(y, m))
  end
  local t = { string.format("%04d-%02d-%02d", y, m, d) }
  local head_spaces = int(1, 12) == 1 and "  " or " "
  if head_spaces ~= " " then
    canonical = false
  end
  if int(1, 10) <= 8 then
    local wd = weekday(y, m, d)
    if int(1, 15) == 1 then
      t[#t + 1] = wd -- glued to the date
      canonical = false
    else
      t[#t + 1] = head_spaces .. wd
    end
  end
  if int(1, 10) <= 6 then
    local h = int(0, 23)
    local hs = (h < 10 and int(1, 2) == 1) and tostring(h) or string.format("%02d", h)
    t[#t + 1] = string.format(" %s:%02d", hs, int(0, 59))
    if int(1, 10) <= 4 then
      local eh = int(0, 23)
      local ehs = (eh < 10 and int(1, 3) == 1) and tostring(eh) or string.format("%02d", eh)
      t[#t + 1] = string.format("-%s:%02d", ehs, int(0, 59))
    end
  end
  local rest_from = #table.concat(t)
  for _ = 1, int(0, 2) do
    local kind = int(1, 5)
    local mark = ({ "+", "++", ".+", "-", "--" })[kind]
    local ck = mark .. int(0, 15) .. UNITS[int(1, 5)]
    if kind <= 3 and int(1, 6) == 1 then
      ck = ck .. "/" .. int(1, 9) .. UNITS[int(2, 5)]
    end
    if kind <= 3 and int(1, 10) == 1 then
      ck = ck .. "[wd]"
      canonical = false
    end
    if int(1, 15) == 1 then
      t[#t + 1] = "  " .. ck
      canonical = false
    else
      t[#t + 1] = " " .. ck
    end
  end
  if int(1, 12) == 1 then
    t[#t + 1] = " foo"
    canonical = false
  end
  local body = table.concat(t)
  if #body - rest_from > 16 then
    canonical = false
  end
  local close = open == "<" and ">" or "]"
  return open .. body .. close, canonical
end

local function gen_line(int)
  if int(1, 5) == 1 then
    -- CLOCK lines: indented or not, either case, one or two stamps, a
    -- sum or none, trailing text, a bracketed word.
    local head = ({ "CLOCK: ", "  CLOCK: ", "clock: ", "\tClock: " })[int(1, 4)]
    local a = gen_stamp(int, "[")
    if int(1, 6) == 1 then
      return head .. a
    end
    local b = gen_stamp(int, "[")
    local tail = ({ " =>  1:30", "", " =>  1:30 foo", " [foo]", " foo => 9:00" })[int(1, 5)]
    return head .. a .. ({ "--", "-" })[int(1, 2)] .. b .. tail
  end
  local s = gen_stamp(int, int(1, 2) == 1 and "<" or "[")
  if int(1, 12) == 1 then
    -- A diary sexp beside the stamp: only the stamp shifts.
    return "<%%(diary-float t 4 2)> " .. s
  end
  return (int(1, 3) == 1 and "SCHEDULED: " or "") .. s
end

-- Canonical per NORMALIZE.md, decided again from the text.
local function canonical(stamp)
  local o, c = stamp:sub(1, 1), stamp:sub(-1)
  if (o == "<") ~= (c == ">") then
    return false
  end
  local rest = stamp:sub(2, -2):match("^%d%d%d%d%-%d%d%-%d%d(.*)$")
  if not rest then
    return false
  end
  local wd = rest:match("^ %a+")
  if wd then
    rest = rest:sub(#wd + 1)
  end
  local tm = rest:match("^ %d%d?:%d%d")
  if tm then
    rest = rest:sub(#tm + 1)
  end
  if #rest > 16 then
    return false
  end
  rest = rest:gsub("^%-%d%d?:%d%d", "", 1)
  while rest ~= "" do
    local n = rest:match("^ [%.%+]?%+%d+[hdwmy]/%d+[hdwmy]()")
      or rest:match("^ [%.%+]?%+%d+[hdwmy]()")
      or rest:match("^ %-%-?%d+[hdwmy]()")
    if not n then
      return false
    end
    rest = rest:sub(n)
  end
  return true
end

local function stamps_of(line)
  local out, pos = {}, 0
  while true do
    local s = line:find("[<%[]%d%d%d%d%-%d%d%-%d%d", pos + 1)
    if not s then
      return out
    end
    local p = at.find(line, s - 1)
    if p then
      out[#out + 1] = p
      pos = p.c + 1
    else
      pos = s
    end
  end
end

local UNIT_INDEX = { d = 1, w = 2, m = 3, y = 4 }

-- The inventory ID that explains a difference on a canonical stamp, if any.
-- Length of the text after the time (or weekday, or date) of stamp `q`.
local function rest_len(q)
  local e = q.minute and q.minute.e or (q.weekday and q.weekday.e) or q.day.e
  return q.c - e
end

local function class_of(line, col, n, counted, overflow, result)
  if result then
    -- Emacs's regexp cannot see its own result past 16 characters.
    for _, q in ipairs(stamps_of(result)) do
      if rest_len(q) > 16 then
        return "TD-121"
      end
    end
  end
  local p = at.find(line, col)
  local unit, ck = at.unit(p, col)
  local clock = line:match("^[ \t]*[Cc][Ll][Oo][Cc][Kk]:") ~= nil
  for _, q in ipairs(clock and stamps_of(line) or { p }) do
    if q.eh and line:sub(q.end_hour.b + 1, q.end_hour.e):match("^%d$") then
      return "TD-120"
    end
  end
  if (unit == "month" or unit == "year") and not overflow then
    local y, m = p.y, p.m
    if unit == "month" then
      m = m + n
      y = y + math.floor((m - 1) / 12)
      m = (m - 1) % 12 + 1
    else
      y = y + n
    end
    if p.d > days_in_month(y, m) then
      return "TD-83"
    end
  end
  if (unit == "rep_unit" or unit == "warn_unit") and ck then
    local i = UNIT_INDEX[ck.u] + n
    if i < 1 or i > 4 then
      return "TD-119"
    end
  end
  if counted and p.eh and (unit == "end_minute" or unit == "minute") then
    local em = p.emi + n
    if em < -60 or em > 119 then
      return "TD-122"
    end
  end
  return nil
end

-- The parts of stamp `q` of `line` a shift reads, cookies without their
-- leading spaces.
local function parts_of(line, q)
  local cookies = {}
  for i, c in ipairs(q.cookies) do
    cookies[i] = line:sub(c.b + 1, c.e):gsub("^[ \t]+", "")
  end
  return {
    date = { q.y, q.m, q.d },
    time = { q.h or false, q.mi or false },
    ["end"] = { q.eh or false, q.emi or false },
    cookies = cookies,
    tail = line:sub(q.tail.b + 1, q.tail.e),
    brackets = q.open .. q.close,
  }
end

local DATE_UNITS = {
  year = true,
  month = true,
  day = true,
  hour = true,
  minute = true,
  end_hour = true,
  end_minute = true,
}

-- Stamp `p` of `line` in the canonical shape: one space between parts,
-- no skip filter, no other text.
local function canonical_twin(line, p)
  local t = { p.open, line:sub(p.o + 2, p.day.e) }
  if p.weekday then
    t[#t + 1] = " " .. line:sub(p.weekday.b + 1, p.weekday.e)
  end
  if p.hour then
    t[#t + 1] = " " .. line:sub(p.hour.b + 1, p.minute.e)
    if p.end_hour then
      t[#t + 1] = "-" .. line:sub(p.end_hour.b + 1, p.end_minute.e)
    end
  end
  for _, c in ipairs(p.cookies) do
    local text = line:sub(c.b + 1, c.e):gsub("^[ \t]+", ""):gsub("%[[^%]]*%]$", "")
    t[#t + 1] = " " .. text
  end
  t[#t + 1] = p.close
  return table.concat(t)
end

local function strip_filters(cookies)
  local out = {}
  for i, c in ipairs(cookies) do
    out[i] = c:gsub("%[[^%]]*%]$", "")
  end
  return out
end

-- organ's invariants on a stamp outside the canonical shape (TD-121): a
-- bracket toggle changes the two brackets only.  Any other shift keeps
-- the text outside the stamps (a CLOCK line's sum recomputed), and the
-- result re-parses to the same parts except the shifted one: a date or
-- time unit changes only the shifted stamp's date and times (keeping
-- which it has), a cookie unit only that cookie's number or unit.  The
-- shifted stamp, and both stamps of a CLOCK line, carry the weekday of
-- their date.  The cursor stays in the part it edits, and the shifted
-- stamp's parts equal those of its canonical twin shifted the same way,
-- so spacing and other text never change what a shift does.
local function invariants(line, col, r, n, counted, overflow)
  if not r then
    return "no result"
  end
  if r.message then
    if #r.line ~= #line then
      return "toggle changed the length"
    end
    local p = at.find(line, col)
    for i = 1, #line do
      if line:byte(i) ~= r.line:byte(i) and i ~= p.o + 1 and i ~= p.c + 1 then
        return "toggle changed more than the brackets"
      end
    end
    return nil
  end
  local before, after = stamps_of(line), stamps_of(r.line)
  if #before ~= #after then
    return "stamp count changed"
  end
  local clock = line:match("^[ \t]*[Cc][Ll][Oo][Cc][Kk]:") ~= nil
  local shifted_p = at.find(line, col)
  for i, c in ipairs(shifted_p.cookies) do
    c.index = i
  end
  local unit, ck = at.unit(shifted_p, col)
  local prev_b, prev_a = 0, 0
  local sk
  for k, p in ipairs(before) do
    local q = after[k]
    if p.o <= col and col <= p.c then
      sk = k
    end
    if line:sub(prev_b + 1, p.o) ~= r.line:sub(prev_a + 1, q.o) then
      return "text between stamps changed"
    end
    prev_b, prev_a = p.c + 1, q.c + 1
    local shifted = p.o <= col and col <= p.c
    local a, b = parts_of(line, p), parts_of(r.line, q)
    if a.brackets ~= b.brackets or a.tail ~= b.tail or #a.cookies ~= #b.cookies then
      return "brackets, tail or cookie count changed"
    end
    local date_shift = shifted and DATE_UNITS[unit]
    if not date_shift then
      if not vim.deep_equal({ a.date, a.time, a["end"] }, { b.date, b.time, b["end"] }) then
        return "date or time changed on an unshifted part"
      end
    elseif
      (a.time[1] == false) ~= (b.time[1] == false)
      or (a["end"][1] == false) ~= (b["end"][1] == false)
    then
      return "a time appeared or vanished"
    end
    for i, c in ipairs(a.cookies) do
      local d = b.cookies[i]
      if shifted and ck and ck.index == i then
        if
          c:match("^[%.%+%-]+") ~= d:match("^[%.%+%-]+")
          or c:match("[/%[].*$") ~= d:match("[/%[].*$")
        then
          return "the edited cookie changed outside its number and unit"
        end
      elseif c ~= d then
        return "a cookie not shifted changed"
      end
    end
    if clock or shifted then
      local wd = weekday(q.y, q.m, q.d)
      if not q.weekday or r.line:sub(q.weekday.b + 1, q.weekday.e) ~= wd then
        return "weekday does not match the date"
      end
    end
  end
  local rest_b, rest_a = line:sub(prev_b + 1), r.line:sub(prev_a + 1)
  if clock and #before == 2 then
    local kept = rest_b:match("^[ \t]*=>") and "" or rest_b
    local q1, q2 = after[1], after[2]
    local t1 = wall_seconds(q1.y, q1.m, q1.d, q1.h or 0, q1.mi or 0)
    local t2 = wall_seconds(q2.y, q2.m, q2.d, q2.h or 0, q2.mi or 0)
    -- Whole minutes of the magnitude, as Emacs (an LMT offset has seconds).
    local am = math.floor(math.abs(t2 - t1) / 60)
    local sum = string.format(t2 < t1 and "-%d:%02d" or "%2d:%02d", math.floor(am / 60), am % 60)
    if rest_a ~= kept .. " => " .. sum then
      return "CLOCK sum is not the stamps' duration after the kept text"
    end
  elseif rest_b ~= rest_a then
    return "text after the stamps changed"
  end
  if unit ~= "none" then
    local p = before[sk]
    local twin = canonical_twin(line, p)
    -- The twin's column for `col`: the spaces removed before it taken off.
    local tcol = col
    local function gap(b, len)
      if col >= b + len then
        tcol = tcol + 1 - len
      elseif col >= b then
        tcol = tcol - (col - b)
      end
    end
    if p.weekday then
      gap(p.day.e, p.weekday.b - p.day.e)
    end
    if p.hour then
      local prev = p.weekday and p.weekday.e or p.day.e
      gap(prev, p.hour.b - prev)
    end
    for _, c in ipairs(p.cookies) do
      gap(c.b, #line:sub(c.b + 1, c.e):match("^[ \t]*"))
    end
    tcol = tcol - p.o
    local function unit_at(text, c)
      local tp = at.find(text, c)
      if not tp then
        return nil
      end
      for i, k in ipairs(tp.cookies) do
        k.index = i
      end
      local u, k = at.unit(tp, c)
      return u, k and k.index
    end
    local u, i = unit_at(twin, tcol)
    -- The cursor is compared only where the twin holds the same column.
    local exact = u == unit and i == (ck and ck.index)
    if u ~= unit or i ~= (ck and ck.index) then
      -- Text the twin drops held the cursor: the nearest column that
      -- edits the same part.
      local want = tcol
      tcol = nil
      for c = 0, #twin - 1 do
        u, i = unit_at(twin, c)
        if
          u == unit
          and i == (ck and ck.index)
          and (not tcol or math.abs(c - want) < math.abs(tcol - want))
        then
          tcol = c
        end
      end
    end
    if not tcol then
      return "no column of the canonical twin " .. twin .. " edits " .. unit
    end
    -- The twin in the line's place, so a CLOCK line's other stamp is
    -- rewritten around it as around the stamp.
    local twin_line = line:sub(1, p.o) .. twin .. line:sub(p.c + 2)
    tcol = tcol + p.o
    local rt = shift.shift(twin_line, tcol, n, counted, { rounding = 5, overflow = overflow })
    local a = parts_of(r.line, after[sk])
    local b = parts_of(rt.line, stamps_of(rt.line)[sk])
    if
      not vim.deep_equal(
        { a.date, a.time, a["end"], strip_filters(a.cookies) },
        { b.date, b.time, b["end"], b.cookies }
      )
    then
      return "shifts differently from its canonical twin " .. twin .. " -> " .. rt.line
    end
    -- The cursor lands on the part the twin's cursor lands on.
    local ru, ri = unit_at(r.line, r.col)
    local tu, ti = unit_at(rt.line, rt.col)
    if exact and (ru ~= tu or ri ~= ti) then
      return string.format(
        "cursor on %s%s, its canonical twin's on %s%s",
        tostring(ru),
        ri and (" " .. ri) or "",
        tostring(tu),
        ti and (" " .. ti) or ""
      )
    end
  end
  return nil
end

-- A class excuses a difference only while its ID is ruled KEEP (any
-- form) or has an organ-target oracle.
local function ruled(id, problems)
  for l in io.lines(root .. "/tests/conformance/ids.tsv") do
    local i, ruling, _, oracle = l:match("^(%S+)\t(%S+)\t(%S+)\t(%S+)")
    if i == id then
      if ruling:match("KEEP") or oracle == "organ-target" then
        return true
      end
      problems[#problems + 1] = id .. " is ruled " .. ruling .. " with oracle " .. oracle
      return false
    end
  end
  problems[#problems + 1] = id .. " is not in ids.tsv"
  return false
end

if vim.fn.executable("emacs") ~= 1 then
  if vim.env.CI then
    io.write("conformance shift: FAIL (emacs not installed, and CI must run the gate)\n")
    os.exit(1)
  end
  io.write("conformance shift: SKIP (emacs not installed)\n")
  os.exit(0)
end

local problems = {}
for id in pairs(CLASSES) do
  ruled(id, problems)
end

local dir = vim.fn.tempname()
vim.fn.mkdir(dir, "p")
local stats = { items = 0, canonical = 0, classed = 0, disagree = 0, skipped = 0 }
local shown = 0

local function report(fmt, ...)
  stats.disagree = stats.disagree + 1
  shown = shown + 1
  if shown <= 20 then
    problems[#problems + 1] = string.format(fmt, ...)
  end
end

for _, zone in ipairs(ZONES) do
  for _, overflow in ipairs({ false, true }) do
    local items = {}
    for _, seed in ipairs(SEEDS) do
      local int = new_rng(seed * 31 + (overflow and 7 or 0) + #zone)
      for _ = 1, STAMPS do
        local line = gen_line(int)
        local pos = 1
        while true do
          local s = line:find("[<%[]%d%d%d%d%-", pos)
          if not s then
            break
          end
          local p = at.find(line, s - 1)
          for col = p.o, p.c do
            local combo = COMBOS[int(1, #COMBOS)]
            local unit = at.unit(p, col)
            if not overflow or unit == "month" or unit == "year" then
              items[#items + 1] =
                { seed = seed, col = col, n = combo[1], counted = combo[2], line = line }
            end
          end
          pos = p.c + 2
        end
      end
    end
    local inf, outf = dir .. "/in.tsv", dir .. "/out.tsv"
    local lines = {}
    for i, it in ipairs(items) do
      lines[i] = string.format("%d\t%d\t%d\t%s", it.col, it.n, it.counted and 1 or 0, it.line)
    end
    vim.fn.writefile(lines, inf)
    local log = vim.fn.system({
      "env",
      "TZ=" .. zone,
      "LC_ALL=C",
      "timeout",
      "-k",
      "5",
      "900",
      "emacs",
      "--batch",
      "-Q",
      "-l",
      root .. "/tests/conformance/shift/emacs.el",
      "--eval",
      string.format("(conformance-shift-run %q %q)", inf, outf),
    })
    if vim.v.shell_error ~= 0 then
      problems[#problems + 1] = string.format(
        "emacs failed under %s (exit %d): %s",
        zone,
        vim.v.shell_error,
        log:sub(1, 2000)
      )
      break
    end
    local want = vim.fn.readfile(outf)
    if #want ~= #items then
      problems[#problems + 1] = string.format("emacs wrote %d lines for %d items", #want, #items)
    end
    vim.env.TZ = zone
    for i, it in ipairs(items) do
      stats.items = stats.items + 1
      local r =
        shift.shift(it.line, it.col, it.n, it.counted, { rounding = 5, overflow = overflow })
      local p = at.find(it.line, it.col)
      local stamp = it.line:sub(p.o + 1, p.c + 1)
      local got = r and string.format("%s\t%d", r.line, r.col) or "!! nil"
      local ambiguous = zone ~= "UTC"
        and ((want[i] or ""):match("2026%-11%-01 %a+ 0?1:") or got:match("2026%-11%-01 %a+ 0?1:"))
      local clock_other = false
      if it.line:match("^[ \t]*[Cc][Ll][Oo][Cc][Kk]:") then
        -- Every stamp of a CLOCK line takes part in its duration.
        for _, q in ipairs(stamps_of(it.line)) do
          if not canonical(it.line:sub(q.o + 1, q.c + 1)) then
            clock_other = true
          end
        end
      end
      if ambiguous then
        stats.skipped = stats.skipped + 1
      elseif canonical(stamp) and not clock_other then
        stats.canonical = stats.canonical + 1
        if got ~= want[i] then
          local cls = class_of(it.line, it.col, it.n, it.counted, overflow, r and r.line)
          if cls then
            stats.classed = stats.classed + 1
          else
            report(
              "%s%s seed %d: %q col %d n %d%s\n    emacs: %s\n    organ: %s",
              zone,
              overflow and " overflow" or "",
              it.seed,
              it.line,
              it.col,
              it.n,
              it.counted and " (count)" or "",
              tostring(want[i]),
              got
            )
          end
        end
      else
        local why = invariants(it.line, it.col, r, it.n, it.counted, overflow)
        if why then
          report(
            "%s seed %d: %q col %d n %d: %s -> %s",
            zone,
            it.seed,
            it.line,
            it.col,
            it.n,
            why,
            got
          )
        end
      end
    end
    vim.env.TZ = "UTC"
  end
end
vim.fn.delete(dir, "rf")

if stats.disagree > 0 then
  problems[#problems + 1] = string.format("%d unexplained", stats.disagree)
end
local summary = string.format(
  "%d seeds, %d zones, %d items, %d canonical, %d in recorded classes, %d skipped (repeated hour)",
  #SEEDS,
  #ZONES,
  stats.items,
  stats.canonical,
  stats.classed,
  stats.skipped
)
if #problems == 0 then
  io.write("conformance shift ok (" .. summary .. ")\n")
  os.exit(0)
end
io.write(string.format("conformance shift: FAIL (%d problem(s); %s)\n", #problems, summary))
for _, msg in ipairs(problems) do
  io.write("  " .. msg .. "\n")
end
os.exit(1)
