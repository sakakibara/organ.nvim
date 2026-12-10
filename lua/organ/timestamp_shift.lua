-- Shift the timestamp at a column, as `org-timestamp-change` with
-- `org-modify-ts-extra` and `org-clock-update-time-maybe`.  Pure: takes a
-- line and returns the new line.

local M = {}

local at = require("organ.timestamp_at")

local UNITS = { "d", "w", "m", "y" }
local UNIT_INDEX = { d = 1, w = 2, m = 3, y = 4 }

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

-- Days since 1970-01-01 of a proleptic Gregorian date (Hinnant).
local function days_from_civil(y, m, d)
  y = y - (m <= 2 and 1 or 0)
  local era = math.floor(y / 400)
  local yoe = y - era * 400
  local doy = math.floor((153 * (m + (m > 2 and -3 or 9)) + 2) / 5) + d - 1
  return era * 146097 + yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy - 719468
end

local function civil_from_days(z)
  z = z + 719468
  local era = math.floor(z / 146097)
  local doe = z - era * 146097
  local yoe = math.floor(
    (doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365
  )
  local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
  local mp = math.floor((5 * doy + 2) / 153)
  local m = mp + (mp < 10 and 3 or -9)
  return yoe + era * 400 + (m <= 2 and 1 or 0), m, doy - math.floor((153 * mp + 2) / 5) + 1
end

-- The fields carried as wall time without a zone, for dates mktime cannot
-- represent (before 1900 on macOS).
local function civil(y, mo, d, h, mi)
  y, mo = y + math.floor((mo - 1) / 12), (mo - 1) % 12 + 1
  local mins = (days_from_civil(y, mo, 1) + d - 1) * 1440 + h * 60 + mi
  local days = math.floor(mins / 1440)
  local cy, cm, cd = civil_from_days(days)
  local rest = mins - days * 1440
  local t =
    { year = cy, month = cm, day = cd, hour = math.floor(rest / 60), min = rest % 60, sec = 0 }
  t.wday = (days + 4) % 7 + 1
  return t, mins * 60
end

local WEEKDAYS = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }

-- Seconds since the epoch of wall time `w` (seconds as if UTC) in the
-- local zone, read from the zone's own history as mktime would; for a
-- zone that history cannot read (a POSIX rule, TZDIR), at the offset
-- mktime gives 1900-01-01.
local function zoned(w)
  local ok, t = pcall(function()
    local tz = require("organ.elisp.tz")
    local z = tz.local_zone()
    local t0 = w - tz.at(z, w)
    return w - tz.at(z, t0)
  end)
  if ok and t then
    return t
  end
  local w1900 = select(2, civil(1900, 1, 1, 0, 0))
  return w - (w1900 - os.time({ year = 1900, month = 1, day = 1, hour = 0, min = 0, sec = 0 }))
end

-- Local wall time through mktime, as Emacs's encode-time: out-of-range
-- fields carry, and a time in a DST gap moves.  A date mktime refuses
-- (before 1900 on macOS) is carried without the system clock instead of
-- being misread.
local function encode(y, mo, d, h, mi)
  local ok, t = pcall(os.time, { year = y, month = mo, day = d, hour = h, min = mi, sec = 0 })
  if ok and t and t ~= -1 then
    return os.date("*t", t), t
  end
  local f, s = civil(y, mo, d, h, mi)
  return f, zoned(s)
end

-- End time moved by `minutes`, wrapping within the day.
local function move_end(eh, em, minutes)
  local total = (eh * 60 + em + minutes) % 1440
  return math.floor(total / 60), total % 60
end

local function sub(line, b, e)
  return line:sub(b + 1, e)
end

-- The new text of stamp `p` in `line`: date and time from `t`, end time
-- and cookies from `p` after `edit`.
local function render(line, p, t, eh, em, cookies)
  local out = {
    p.open,
    string.format(
      "%04d-%02d-%02d %s",
      t.year,
      t.month,
      t.day,
      WEEKDAYS[civil(t.year, t.month, t.day, 0, 0).wday]
    ),
  }
  local col = {}
  col.weekday_last = p.o + #out[1] + #out[2] - 1
  if p.hour then
    out[#out + 1] = string.format(" %02d:%02d", t.hour, t.min)
    local before = p.o + #table.concat(out)
    col.colon = before - 3
    col.minute_last = before - 1
    if eh then
      out[#out + 1] = string.format("-%02d:%02d", eh, em)
    end
  end
  for _, ck in ipairs(cookies) do
    out[#out + 1] = " " .. ck:gsub("^[ \t]+", "")
  end
  out[#out + 1] = sub(line, p.tail.b, p.tail.e)
  out[#out + 1] = p.close
  local text = table.concat(out)
  col.close = p.o + #text - 1
  return text, col
end

local function cookie_texts(line, p)
  local t = {}
  for i, ck in ipairs(p.cookies) do
    t[i] = sub(line, ck.b, ck.e)
  end
  return t
end

-- Replace the cookie part of `ck` (number or unit) in its own text.
local function edit_cookie(line, ck, which, value)
  local text = sub(line, ck.b, ck.e)
  local sp = which == "number" and ck.number or ck.unit
  local rel_b, rel_e = sp.b - ck.b, sp.e - ck.b
  return text:sub(1, rel_b) .. value .. text:sub(rel_e + 1)
end

-- The line with the stamp at `p` rewritten after changing `unit` by `n`.
local function rewrite(line, p, unit, ck, n, counted, opts)
  local y, mo, d = p.y, p.m, p.d
  local h, mi = p.h or 0, p.mi or 0
  local eh, em = p.eh, p.emi
  local cookies = cookie_texts(line, p)
  local step = 1
  local increment = n
  if unit == "minute" and not counted then
    step = math.max(opts.rounding or 5, 1)
    increment = step * (n > 0 and 1 or -1)
    local rem = mi % step
    if rem ~= 0 then
      mi = mi + (n > 0 and -rem or step - rem)
    end
  end
  if unit == "minute" then
    mi = mi + increment
  elseif unit == "hour" then
    h = h + n
  elseif unit == "day" then
    d = d + n
  elseif unit == "month" or unit == "year" then
    if unit == "month" then
      mo = mo + n
    else
      y = y + n
    end
    if not opts.overflow then
      y = y + math.floor((mo - 1) / 12)
      mo = (mo - 1) % 12 + 1
      d = math.min(d, days_in_month(y, mo))
    end
  end
  local t = encode(y, mo, d, h, mi)
  if eh and unit == "hour" then
    eh, em = move_end(eh, em, n * 60)
  elseif eh and unit == "minute" then
    local delta = step * n
    local rem = em % step
    if rem ~= 0 then
      em = em + (delta > 0 and -rem or step - rem)
    end
    eh, em = move_end(eh, em, delta)
  elseif unit == "end_hour" then
    eh, em = move_end(eh, em, n * 60)
  elseif unit == "end_minute" then
    eh, em = move_end(eh, em, n)
  elseif unit == "rep_unit" or unit == "warn_unit" then
    local i = math.max(1, math.min(4, UNIT_INDEX[ck.u] + n))
    cookies[ck.index] = edit_cookie(line, ck, "unit", UNITS[i])
  elseif unit == "rep_number" then
    cookies[ck.index] = edit_cookie(line, ck, "number", tostring(math.max(1, ck.n + n)))
  elseif unit == "warn_number" then
    cookies[ck.index] = edit_cookie(line, ck, "number", tostring(math.max(0, ck.n + n)))
  end
  local text, col = render(line, p, t, eh, em, cookies)
  return line:sub(1, p.o) .. text .. line:sub(p.c + 2), col
end

local function clock_duration(a, b)
  local _, ta = encode(a.year, a.month, a.day, a.hour, a.min)
  local _, tb = encode(b.year, b.month, b.day, b.hour, b.min)
  local s = ta - tb
  local neg = s < 0
  s = math.abs(s)
  local hh = math.floor(s / 3600)
  local mm = math.floor((s - hh * 3600) / 60)
  return string.format(neg and "-%d:%02d" or "%2d:%02d", hh, mm)
end

local function stamp_time(p)
  return { year = p.y, month = p.m, day = p.d, hour = p.h or 0, min = p.mi or 0, sec = 0 }
end

--- The CLOCK line `line` with both stamps normalised and its duration
--- recomputed, as `org-clock-update-time-maybe`, or nil when `line` is
--- not a two-stamp CLOCK line.
function M.update_clock(line)
  local pre = line:match("^([ \t]*[Cc][Ll][Oo][Cc][Kk]: *)[<%[]")
  if not pre then
    return nil
  end
  local p1 = at.find(line, #pre)
  if not p1 or p1.o ~= #pre then
    return nil
  end
  local dashes = line:match("^%-+", p1.c + 2)
  if not dashes then
    return nil
  end
  local o2 = p1.c + 1 + #dashes
  local p2 = at.find(line, o2)
  if not p2 or p2.o ~= o2 then
    return nil
  end
  line = rewrite(line, p2, "none", nil, 0, false, {})
  line = rewrite(line, p1, "none", nil, 0, false, {})
  p1 = at.find(line, #pre)
  p2 = at.find(line, p1.c + 1 + #dashes)
  local rest = line:sub(p2.c + 2)
  if rest:match("^[ \t]*=>") then
    line = line:sub(1, p2.c + 1)
  end
  return line .. " => " .. clock_duration(stamp_time(p2), stamp_time(p1))
end

-- Column `col` of stamp `p` after `render` writes one space before the
-- weekday, the time and each cookie: moved by the spaces removed (or
-- added) before it, so the cursor stays on its part.  A column inside
-- removed spaces lands on the one space left.
local function respaced_col(line, p, col)
  local gaps = {}
  if p.weekday then
    gaps[#gaps + 1] = { p.day.e, p.weekday.b - p.day.e }
  end
  if p.hour then
    local prev = p.weekday and p.weekday.e or p.day.e
    gaps[#gaps + 1] = { prev, p.hour.b - prev }
  end
  for _, ck in ipairs(p.cookies) do
    gaps[#gaps + 1] = { ck.b, #sub(line, ck.b, ck.e):match("^[ \t]*") }
  end
  local delta = 0
  for _, g in ipairs(gaps) do
    if col >= g[1] + g[2] then
      delta = delta + 1 - g[2]
    elseif col >= g[1] then
      return g[1] + delta
    end
  end
  return col + delta
end

--- Shift the timestamp containing 0-based column `col` of `line` by `n`
--- (negative to go back).  `counted` is true when the user typed a
--- count.  `opts.rounding` is the minute step, `opts.overflow` lets a
--- month or year shift overflow the month's end.  Returns nil when no
--- timestamp contains `col`, else { line, col, message }.
function M.shift(line, col, n, counted, opts)
  opts = opts or {}
  local p = at.find(line, col)
  if not p then
    return nil
  end
  for i, ck in ipairs(p.cookies) do
    ck.index = i
  end
  local unit, ck = at.unit(p, col)
  if unit == "bracket" then
    local open = p.open == "<" and "[" or "<"
    local close = open == "<" and ">" or "]"
    local new = line:sub(1, p.o) .. open .. line:sub(p.o + 2, p.c) .. close .. line:sub(p.c + 2)
    return {
      line = new,
      col = col,
      message = open == "<" and "Timestamp is now active" or "Timestamp is now inactive",
    }
  end
  local new, c = rewrite(line, p, unit, ck, n, counted, opts)
  local back = at.find(new, p.o)
  if not back or back.o ~= p.o then
    -- A year past 9999 or before 0 makes a stamp nothing reads back.
    return {
      line = line,
      col = col,
      message = "Cannot shift a timestamp outside years 0000..9999",
      warn = true,
    }
  end
  col = respaced_col(line, p, col)
  local cur = col
  if unit == "day" then
    cur = math.min(c.weekday_last, col)
  elseif unit == "hour" then
    cur = math.min(c.colon, col)
  elseif unit == "minute" then
    cur = math.min(c.minute_last, col)
  elseif unit ~= "year" and unit ~= "month" then
    cur = math.min(c.close, col)
  end
  local clocked = M.update_clock(new)
  if clocked then
    -- The CLOCK line's earlier stamp is re-spaced too: move the cursor by
    -- the spaces that removes (none on a canonical stamp, where Emacs
    -- keeps the column).
    local first = at.find(new, (new:find("[<%[]")) - 1)
    if first and first.o < p.o then
      cur = cur + respaced_col(new, first, first.c + 1) - (first.c + 1)
    end
  end
  return { line = clocked or new, col = cur }
end

return M
