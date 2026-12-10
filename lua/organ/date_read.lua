-- Read an answer typed at a date prompt, as `org-read-date-analyze`.
--
-- The accepted forms are the ones the org manual documents for the
-- date/time prompt: absolute dates, month and weekday names, ISO week
-- dates, relative offsets, clock times and time ranges.  An answer
-- matching none of them yields nil so the caller can report it instead
-- of writing a date that merely looks right.  Fields the answer leaves
-- out come from a default time (the stamp being changed), except where
-- the prompt's prefer-future rules take them from now.

local M = {}

local DAY = 86400

local MONTHS = {
  jan = 1,
  feb = 2,
  mar = 3,
  apr = 4,
  may = 5,
  jun = 6,
  jul = 7,
  aug = 8,
  sep = 9,
  oct = 10,
  nov = 11,
  dec = 12,
  january = 1,
  february = 2,
  march = 3,
  april = 4,
  june = 6,
  july = 7,
  august = 8,
  september = 9,
  october = 10,
  november = 11,
  december = 12,
}

local WEEKDAYS = {
  sun = 0,
  mon = 1,
  tue = 2,
  wed = 3,
  thu = 4,
  fri = 5,
  sat = 6,
  sunday = 0,
  monday = 1,
  tuesday = 2,
  wednesday = 3,
  thursday = 4,
  friday = 5,
  saturday = 6,
}

local UNITS = { h = true, d = true, w = true, m = true, y = true }

-- A two-digit year after `-`, `/` or an ISO week, as
-- `org-small-year-to-year`: within the next 30 years, else the past.
local function small_year(n, now_year)
  if n >= 100 then
    return n
  end
  local century = math.floor(now_year / 100)
  local offset = n - now_year % 100
  if offset > 30 then
    return (century - 1) * 100 + n
  elseif offset > -70 then
    return century * 100 + n
  end
  return (century + 1) * 100 + n
end

-- A bare year or one after a month name, as `parse-time-string`.
local function parse_time_year(n)
  if n <= 49 then
    return 2000 + n
  elseif n <= 110 then
    return 1900 + n
  end
  return n
end

local function weekday_of(y, m, d)
  return os.date("*t", os.time({ year = y, month = m, day = d, hour = 12 })).wday - 1
end

-- Calendar date of ISO weekday `dow` (1 = Monday ... 7 = Sunday) in ISO
-- week `week` of `year`.  January 4 always falls in ISO week 1.
local function iso_week_date(year, week, dow)
  local jan4 = os.time({ year = year, month = 1, day = 4, hour = 12 })
  if not jan4 or jan4 == -1 then
    return nil
  end
  local jan4_dow = (os.date("*t", jan4).wday + 5) % 7 + 1
  local t = os.date("*t", jan4 + ((week - 1) * 7 + dow - jan4_dow) * DAY)
  return t.year, t.month, t.day
end

local function meridiem(hour, ap)
  if ap == "am" then
    return hour % 12
  elseif ap == "pm" then
    return hour % 12 + 12
  end
  return hour
end

-- One clock reading: `9:30`, `9:30pm`, `9pm`, `9h`, `9h30`.
local function clock(tok)
  local h, mi, ap = tok:match("^(%d+):(%d%d)([ap]m)$")
  if h then
    return meridiem(tonumber(h), ap), tonumber(mi)
  end
  h, mi = tok:match("^(%d+):(%d%d)$")
  if h then
    return tonumber(h), tonumber(mi)
  end
  h, ap = tok:match("^(%d+)([ap]m)$")
  if h then
    return meridiem(tonumber(h), ap), 0
  end
  h, mi = tok:match("^(%d+)h(%d%d)$")
  if h then
    return tonumber(h), tonumber(mi)
  end
  h = tok:match("^(%d+)h$")
  if h then
    return tonumber(h), 0
  end
  return nil
end

-- A clock reading, a `-`/`--` separated range, or a start plus a
-- `+HH:MM` duration.  Returns start hour, start minute, end hour, end
-- minute.
local function time_spec(tok)
  local from, to = tok:match("^(.-)%-%-?(.+)$")
  if from then
    local h, mi = clock(from)
    local eh, emi = clock(to)
    if h and eh then
      return h, mi, eh, emi
    end
    return nil
  end
  local dur
  from, dur = tok:match("^(.-)%+(.+)$")
  if from then
    local h, mi = clock(from)
    local dh, dmi = dur:match("^(%d+):(%d%d)$")
    if h and dh then
      local total = h * 60 + mi + tonumber(dh) * 60 + tonumber(dmi)
      return h, mi, math.floor(total / 60) % 24, total % 60
    end
    return nil
  end
  local h, mi = clock(tok)
  if h then
    return h, mi
  end
  return nil
end

-- An absolute date: `20260915`, `2026-09-15` (year first), `9/15/2026`
-- (year last), `9-15` and `9/15` (no year).  Returns year (nil when
-- absent), month, day.
local function date_spec(tok)
  local y, m, d = tok:match("^(%d%d%d%d)(%d%d)(%d%d)$")
  if y then
    return tonumber(y), tonumber(m), tonumber(d)
  end
  local a, b, c = tok:match("^(%d+)%-(%d+)%-(%d+)$")
  if a then
    return tonumber(a), tonumber(b), tonumber(c)
  end
  a, b, c = tok:match("^(%d+)/(%d+)/(%d+)$")
  if a then
    return tonumber(c), tonumber(a), tonumber(b)
  end
  a, b, c = tok:match("^(%d+)%.(%d+)%.(%d+)$")
  if a then
    return tonumber(c), tonumber(b), tonumber(a)
  end
  a, b = tok:match("^(%d+)%.(%d+)%.?$")
  if a then
    a, b = tonumber(a), tonumber(b)
    if a >= 1 and a <= 31 and b >= 1 and b <= 12 then
      return nil, b, a
    end
  end
  a, b = tok:match("^(%d+)[-/](%d+)$")
  if a then
    a, b = tonumber(a), tonumber(b)
    if a >= 1 and a <= 12 and b >= 1 and b <= 31 then
      return nil, a, b
    end
  end
  return nil
end

-- `w36`, `w36-3`, `2026-w36`, `2026-w36-3`.  Returns year (nil when
-- absent), week, ISO weekday (nil when absent).
local function week_spec(tok)
  local y, w, d = tok:match("^(%d+)%-w(%d+)%-?(%d*)$")
  if not y then
    w, d = tok:match("^w(%d+)%-?(%d*)$")
    if not w then
      return nil
    end
  end
  d = tonumber(d)
  if d and (d < 0 or d > 7) then
    return nil
  end
  if d == 0 then
    d = 7
  end
  return y and tonumber(y), tonumber(w), d
end

-- A relative date as the answer's first token (`org-read-date-get-relative`):
-- up to two signs, a count, and a unit letter or weekday name.  It is
-- one only with a sign or a weekday.  Returns { n, unit, weekday,
-- dir, from_default } or false when it is none; nil when it is a
-- malformed one.
local function relative_spec(tok)
  local sign, count, word = tok:match("^([+-]?[+-]?)(%d*)(%a*)$")
  if not sign or (sign == "" and not WEEKDAYS[word]) then
    return false
  end
  if word ~= "" and not UNITS[word] and not WEEKDAYS[word] then
    return nil
  end
  return {
    n = tonumber(count) or 1,
    unit = UNITS[word] and word or (word == "" and "d" or nil),
    weekday = WEEKDAYS[word],
    dir = sign:sub(-1) == "-" and -1 or 1,
    from_default = #sign == 2,
  }
end

-- Classify the whitespace-separated tokens of an answer.  Returns nil
-- as soon as one token is unrecognised or repeats a field.
local function classify(tokens)
  local f = { nums = {} }
  local function set(key, value)
    if f[key] ~= nil then
      return false
    end
    f[key] = value
    return true
  end
  for _, tok in ipairs(tokens) do
    local wy, week, wdow = week_spec(tok)
    local y, m, d = date_spec(tok)
    local h, mi, eh, emi = time_spec(tok)
    if week then
      if not set("week", week) then
        return nil
      end
      f.week_year, f.week_dow = wy, wdow
    elseif m then
      if not set("month", m) or not set("day", d) then
        return nil
      end
      f.year, f.year_given = y, y ~= nil
    elseif MONTHS[tok] then
      if not set("month_name", MONTHS[tok]) then
        return nil
      end
    elseif WEEKDAYS[tok] then
      if not set("weekday", WEEKDAYS[tok]) then
        return nil
      end
    elseif h then
      if not set("hour", h) then
        return nil
      end
      f.min, f.end_hour, f.end_min = mi, eh, emi
    elseif tok:match("^%d+$") then
      f.nums[#f.nums + 1] = { value = tonumber(tok), digits = #tok }
    else
      return nil
    end
  end
  return f
end

local function prefer_future_option()
  local v = (require("organ.buf_config").read(nil, "calendar") or {}).read_date_prefer_future
  if v == nil then
    return true
  end
  return v
end

-- nil for a date before 1900, which mktime cannot represent everywhere
-- (macOS), or after 9999, which a stamp's four-digit year cannot hold:
-- refused on every system rather than misread.
local function encode(y, mo, d, h, mi)
  local ok, t = pcall(os.time, { year = y, month = mo, day = d, hour = h, min = mi, sec = 0 })
  local year = ok and t and t ~= -1 and os.date("*t", t).year
  if not year or year < 1900 or year > 9999 then
    return nil
  end
  return t
end

--- Read a date-prompt answer.  `now` and `default` are times (`default`
--- nil means `now`); `opts.prefer_future` (true, false or "time")
--- defaults to `calendar.read_date_prefer_future`.  Returns { time =
--- <os.time value>, with_time = <bool>, end_hm = <"HH:MM"|nil> }, or nil
--- when the answer matches no accepted form.
function M.parse(answer, now, default, opts)
  opts = opts or {}
  local prefer = opts.prefer_future
  if prefer == nil then
    prefer = prefer_future_option()
  end
  now = now or os.time()
  local N = os.date("*t", now)
  local D = os.date("*t", default or now)
  -- mktime's error value, or a default before 1900: any answer read
  -- against it could land before 1900 or on the error's date.
  if default == -1 or D.year < 1900 then
    return nil
  end
  local s = vim.trim(answer or "")
  if s == "" then
    return { time = encode(D.year, D.month, D.day, D.hour, D.min) }
  end
  if s:match("^%.$") then
    s = "+0"
  end
  local tokens = {}
  for tok in s:lower():gmatch("%S+") do
    tokens[#tokens + 1] = tok
  end

  local rel = relative_spec(tokens[1])
  if rel == nil then
    return nil
  end
  if rel then
    table.remove(tokens, 1)
  end
  local f = classify(tokens)
  if not f then
    return nil
  end
  local dated = f.week or f.month or f.month_name or #f.nums > 0 or (rel and f.weekday)
  if rel and dated then
    return nil
  end

  -- The fields the answer gives, as `parse-time-string` reads them.
  local tday, tmonth, tyear, twday = nil, nil, nil, f.weekday
  if f.week then
    if f.month_name or f.month or #f.nums > 1 or (f.week_dow and f.weekday) then
      return nil
    end
    if f.nums[1] then
      tyear = parse_time_year(f.nums[1].value)
    end
  elseif f.month then
    if f.month_name or f.weekday or #f.nums > 0 then
      return nil
    end
    tmonth, tday = f.month, f.day
    tyear = f.year and small_year(f.year, N.year)
  elseif f.month_name then
    if f.weekday or #f.nums > 2 then
      return nil
    end
    tmonth = f.month_name
    -- Each number takes the day if free and in 1..31, else the year;
    -- one that fits neither is refused (Emacs drops it).
    for _, num in ipairs(f.nums) do
      if not tday and num.value >= 1 and num.value <= 31 then
        tday = num.value
      elseif not tyear then
        tyear = parse_time_year(num.value)
      else
        return nil
      end
    end
  elseif #f.nums == 1 then
    if f.weekday then
      return nil
    end
    local n = f.nums[1].value
    if n >= 1 and n <= 31 then
      tday = n
    else
      tyear = parse_time_year(n)
    end
  elseif #f.nums > 1 then
    return nil
  end

  local day = tday or D.day
  local futurep = false
  local month
  if tmonth then
    month = tmonth
  elseif not prefer then
    month = D.month
  elseif tday then
    futurep = true
    month = day < N.day and N.month + 1 or N.month
  else
    month = D.month
  end
  local year
  if tyear then
    year = tyear
  elseif not prefer then
    year = D.year
  elseif futurep then
    year = (month > N.month or day >= N.day) and N.year or N.year + 1
  elseif tmonth then
    if month > N.month then
      year = N.year
    elseif month < N.month or day < N.day then
      year = N.year + 1
    else
      year = N.year
    end
  else
    year = D.year
  end
  local hour, min = f.hour or D.hour, f.min or D.min
  local with_time = f.hour ~= nil

  if
    prefer == "time"
    and not (tday or tmonth or tyear)
    and day == N.day
    and month == N.month
    and year == N.year
    and f.hour
    and (f.hour < N.hour or (f.hour == N.hour and f.min < N.min))
  then
    day = day + 1
  end

  if f.week then
    local wy = f.week_year and small_year(f.week_year, N.year) or tyear or year
    local dow = f.week_dow
    if not dow and twday then
      dow = twday == 0 and 7 or twday
    end
    year, month, day = iso_week_date(wy, f.week, dow or 1)
    if not year then
      return nil
    end
  elseif rel then
    if not rel.from_default then
      year, month, day = N.year, N.month, N.day
    end
    if rel.weekday then
      local base = rel.from_default and D or N
      local delta = (7 + rel.weekday - weekday_of(base.year, base.month, base.day)) % 7
      if delta == 0 then
        delta = 7
      end
      if rel.dir < 0 then
        delta = delta - 7
        if delta == 0 then
          delta = -7
        end
      end
      if rel.n > 1 then
        delta = delta + (rel.n - 1) * 7 * rel.dir
      end
      day = day + delta
    elseif rel.unit == "h" then
      hour = hour + rel.n * rel.dir
      with_time = true
    elseif rel.unit == "d" then
      day = day + rel.n * rel.dir
    elseif rel.unit == "w" then
      day = day + 7 * rel.n * rel.dir
    elseif rel.unit == "m" then
      month = month + rel.n * rel.dir
    elseif rel.unit == "y" then
      year = year + rel.n * rel.dir
    end
  elseif twday and not tday then
    local wd1 = weekday_of(year, month, day)
    day = day + (twday - wd1 + 7) % 7
  end
  if year < 100 then
    year = year + 2000
  end

  local t = encode(year, month, day, hour, min)
  if not t then
    return nil
  end
  return {
    time = t,
    with_time = with_time,
    end_hm = f.end_hour and string.format("%02d:%02d", f.end_hour, f.end_min),
  }
end

return M
