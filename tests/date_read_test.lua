-- organ.date_read: answers typed at a date prompt (capture's `%^t`
-- family, the picker's typed entry, `:Org schedule <answer>`).
--
-- Expected values were taken from `emacs --batch -Q -l org` driving
-- `org-read-date` and `org-insert-timestamp`, with today fixed at
-- 2026-09-05 (a Saturday) in blocks 1-6.
-- Run via: nvim --headless -l tests/date_read_test.lua

local root = vim.fn.getcwd()
dofile(root .. "/tests/_bootstrap.lua")

local ph = require("organ.capture.placeholder")

local NOW = os.time({ year = 2026, month = 9, day = 5, hour = 12, min = 0, sec = 0 })

local function stamp(answer, spec)
  local text, _, why = ph.expand(spec or "%^t", {
    now = NOW,
    prompts = { dates = { answer } },
  })
  return text, why
end

-- 1. Forms org accepts, against what Emacs writes for them.
do
  local cases = {
    -- relative offsets
    { "+1w", "<2026-09-12 Sat>" },
    { "+2d", "<2026-09-07 Mon>" },
    { "-1w", "<2026-08-29 Sat>" },
    { "++3m", "<2026-12-05 Sat>" },
    { ".", "<2026-09-05 Sat>" },
    -- weekday name
    { "fri", "<2026-09-11 Fri>" },
    -- a bare day of month, still ahead this month
    { "25", "<2026-09-25 Fri>" },
    -- month/day ahead this year stays in it ...
    { "12/25", "<2026-12-25 Fri>" },
    -- ... one already past rolls forward a year
    { "3/4", "<2027-03-04 Thu>" },
    -- day-first dotted forms, with and without a year
    { "1.2.", "<2027-02-01 Mon>" },
    { "31.12.", "<2026-12-31 Thu>" },
    { "4.3.2026", "<2026-03-04 Wed>" },
    -- explicit and month-name forms
    { "2026-03-04", "<2026-03-04 Wed>" },
    { "sep 15", "<2026-09-15 Tue>" },
    { "15 sep", "<2026-09-15 Tue>" },
    -- times
    { "10:30", "<2026-09-05 Sat 10:30>" },
    { "wed 10:00", "<2026-09-09 Wed 10:00>" },
    -- ISO week dates; Sunday is 7, and 0 means the same day
    { "2026-W12-3", "<2026-03-18 Wed>" },
    { "2026-W01-1", "<2025-12-29 Mon>" },
    { "2026-W53-7", "<2027-01-03 Sun>" },
    { "2026-W01-0", "<2026-01-04 Sun>" },
  }
  for _, c in ipairs(cases) do
    local got, why = stamp(c[1])
    assert(got == c[2], ("%q -> %q, want %q"):format(c[1], tostring(got), c[2]))
    assert(why == nil, ("%q refused unexpectedly"):format(c[1]))
  end
end

-- 2. A time range keeps both halves.  Emacs inserts the end verbatim
--    (`08:00-9:30`); we pad it, which parses the same and does not
--    depend on how the user happened to type it.
do
  assert(stamp("8:00-10:00") == "<2026-09-05 Sat 08:00-10:00>", stamp("8:00-10:00"))
  local got = stamp("2026-03-04 8:00-9:30")
  assert(got == "<2026-03-04 Wed 08:00-09:30>", got)
end

-- 3. An answer nothing recognises refuses the capture and is reported,
--    never resolved.  Emacs quietly yields today for these, which is how
--    a wrong date used to be written while looking right.
do
  for _, answer in ipairs({ "tomorrow", "yesterday", "asdf", "??", "not a date" }) do
    local got, why = stamp(answer)
    assert(got == nil, ("%q -> %q, want a refusal"):format(answer, tostring(got)))
    assert(why == "unrecognised date: " .. answer, ("%q: %s"):format(answer, tostring(why)))
  end
  -- Emacs ignores a word it cannot read and keeps the weekday, so
  -- `last tuesday` silently means the NEXT one.  Reporting beats
  -- guessing which direction was meant.
  local got, why = stamp("next tuesday")
  assert(got == nil, got)
  assert(why == "unrecognised date: next tuesday", why)
end

-- 4. The placeholder letter still decides time and activeness.
do
  assert(stamp("+1w", "%^t") == "<2026-09-12 Sat>")
  assert(stamp("+1w", "%^T") == "<2026-09-12 Sat 12:00>")
  assert(stamp("+1w", "%^u") == "[2026-09-12 Sat]")
  assert(stamp("+1w", "%^U") == "[2026-09-12 Sat 12:00]")
  -- an answer carrying a time writes one even for the lowercase letter
  assert(stamp("10:30", "%^t") == "<2026-09-05 Sat 10:30>")
  assert(stamp("10:30", "%^u") == "[2026-09-05 Sat 10:30]")
end

-- 5. An empty answer means the default date and reports nothing.
do
  local got, why = stamp("")
  assert(got == "<2026-09-05 Sat>", ("empty -> %q"):format(got))
  assert(why == nil)
end

-- 6. The default (the date being changed) and prefer-future, against
-- `org-read-date` with now Mon 2026-05-04 09:30 and the default given.
do
  local dr = require("organ.date_read")
  local now = os.time({ year = 2026, month = 5, day = 4, hour = 9, min = 30, sec = 0 })
  local def = os.time({ year = 2026, month = 8, day = 20, hour = 7, min = 15, sec = 0 })
  local today14 = os.time({ year = 2026, month = 5, day = 4, hour = 14, min = 0, sec = 0 })
  local function read(answer, default, prefer)
    local r = dr.parse(answer, now, default, { prefer_future = prefer == nil and true or prefer })
    return r and os.date("%Y-%m-%d %H:%M", r.time) .. (r.with_time and " T" or " -") or "refused"
  end
  local cases = {
    { "", def, nil, "2026-08-20 07:15 -" },
    { ".", def, nil, "2026-05-04 07:15 -" },
    { "++3", def, nil, "2026-08-23 07:15 -" },
    { "+3", def, nil, "2026-05-07 07:15 -" },
    { "fri", def, nil, "2026-05-08 07:15 -" },
    { "++fri", def, nil, "2026-08-21 07:15 -" },
    { "2fri", def, nil, "2026-05-15 07:15 -" },
    { "+-3", def, nil, "2026-08-17 07:15 -" },
    { "10:00 fri", def, nil, "2026-08-21 10:00 T" },
    { "10:00 thu", def, nil, "2026-08-20 10:00 T" },
    { "fri 10:00", def, nil, "2026-05-08 10:00 T" },
    { "3pm", def, nil, "2026-08-20 15:00 T" },
    { "+2h", today14, nil, "2026-05-04 16:00 T" },
    { "10", def, nil, "2026-05-10 07:15 -" },
    { "3", def, nil, "2026-06-03 07:15 -" },
    { "3", def, false, "2026-08-03 07:15 -" },
    { "8:00", today14, "time", "2026-05-05 08:00 T" },
    {
      "8:00",
      os.time({ year = 2026, month = 5, day = 8, hour = 14, min = 0 }),
      "time",
      "2026-05-08 08:00 T",
    },
    { "56", def, nil, "1956-08-20 07:15 -" },
    { "jun 15 56", def, nil, "1956-06-15 07:15 -" },
    { "5/30/56", def, nil, "2056-05-30 07:15 -" },
    { "5/30/60", def, nil, "1960-05-30 07:15 -" },
    { "5/30/2050", def, nil, "2050-05-30 07:15 -" },
    { "tomorrow", def, nil, "refused" },
    -- with a month name each number takes the day if free and in
    -- 1..31, else the year; Emacs drops a third (organ refuses it)
    { "sep 2026", now, nil, "2026-09-04 09:30 -" },
    { "2026 sep", now, nil, "2026-09-04 09:30 -" },
    { "sep 45", now, nil, "2045-09-04 09:30 -" },
    { "sep 0", now, nil, "2000-09-04 09:30 -" },
    { "sep 99", now, nil, "1999-09-04 09:30 -" },
    { "sep 45 10", now, nil, "2045-09-10 09:30 -" },
    { "sep 10 0", now, nil, "2000-09-10 09:30 -" },
    { "sep 32 33", now, nil, "refused" },
    -- 50..99 are 19xx; from 100 the year is as typed (here before 1900)
    { "99", now, nil, "1999-05-04 09:30 -" },
    { "100", now, nil, "refused" },
    { "sep 10 105", now, nil, "refused" },
  }
  for _, c in ipairs(cases) do
    local got = read(c[1], c[2], c[3])
    assert(got == c[4], ("%q (prefer %s) -> %s, want %s"):format(c[1], tostring(c[3]), got, c[4]))
  end
end

-- 7. A date before 1900 cannot be represented on every system, nor one
-- after 9999 in a stamp; both are refused rather than read as another.
do
  local dr = require("organ.date_read")
  local now = os.time({ year = 2026, month = 5, day = 4, hour = 9, min = 30, sec = 0 })
  for _, answer in ipairs({
    "1500",
    "sep 1500",
    "1/1/111",
    "1800-W01-1",
    "1899-12-31",
    -- nor after 9999, which a stamp's four-digit year cannot hold
    "20000",
    "jan 5 12345",
    "+8000y",
  }) do
    local r = dr.parse(answer, now, now)
    assert(
      r == nil,
      ("%q -> %s, want a refusal"):format(answer, r and os.date("%Y-%m-%d", r.time) or "")
    )
  end
  -- a default before 1900 (mktime's -1 on macOS) refuses every answer
  local old = os.time({ year = 1850, month = 5, day = 1, hour = 8, min = 0, sec = 0 })
  for _, answer in ipairs({ "", "++1", "2026-05-01" }) do
    assert(dr.parse(answer, now, old) == nil, ("%q against 1850"):format(answer))
  end
  assert(dr.parse("++1", now, -1) == nil, "against -1")
  local r = dr.parse("1900-03-04", now, now)
  assert(r and os.date("%Y-%m-%d", r.time) == "1900-03-04")
end

io.write("date_read ok\n")
os.exit(0)
