-- tests/timestamp_at_test.lua
-- Run via: nvim --headless -l tests/timestamp_at_test.lua
--
-- Expected parts come from Emacs 31.1 (`org-at-timestamp-p`,
-- `org-modify-ts-extra`) on the same stamps and columns.

local root = vim.fn.getcwd()
dofile(root .. "/tests/_bootstrap.lua")

local at = require("organ.timestamp_at")

local failures = 0
local function check(line, col, want, label)
  local p = at.find(line, col)
  local got = p and at.unit(p, col) or "nil"
  if got ~= want then
    failures = failures + 1
    io.stderr:write(
      string.format("FAIL %s: %q col %d: expected %s, got %s\n", label, line, col, want, got)
    )
  end
end

-- Every column of a stamp with a range and both cookies.
do
  local l = "<2026-05-04 Mon 09:30-10:45 +1w -2d>"
  local want = {
    [0] = "bracket",
    "year",
    "year",
    "year",
    "year",
    "year", -- 5: the dash after the year
    "month",
    "month",
    "month", -- 8: the dash after the month
    "day",
    "day",
    "day",
    "day",
    "day",
    "day",
    "day", -- 15: the space before the hour
    "hour",
    "hour",
    "hour", -- 18: the colon
    "minute",
    "minute",
    "minute", -- 21: the range dash
    "end_hour",
    "end_hour",
    "end_hour", -- 24: the end colon
    "end_minute",
    "end_minute",
    "end_minute", -- 27: the space before the repeater
    "none", -- 28: the repeater's `+`
    "rep_number",
    "rep_unit",
    "rep_unit", -- 31: the space after the unit
    "none", -- 32: the warning's `-`
    "warn_number",
    "warn_unit",
    "bracket",
  }
  for col = 0, #l - 1 do
    check(l, col, want[col], "full stamp")
  end
end

-- Cookies the regexp does not reach.
check("<2026-05-04 Mon .+2d/3d>", 18, "none", "habit repeater")
check("<2026-05-04 Mon ++1w -2d>", 22, "none", "warning after ++ repeater")
check("<2026-05-04 Mon ++1w -2d>", 18, "none", "++ repeater")
check("<2026-05-04 Mon +1w --2d>", 22, "none", "-- warning")
check("<2026-05-04 Mon 10:00 +2h>", 23, "none", "hour repeater")
check("<2026-05-04 Mon -2d +1w>", 17, "warn_number", "warning before repeater")
check("<2026-05-04 Mon -2d +1w>", 21, "none", "repeater after warning")
check("<2027-04-30 14:54 +9d/1y -5m>", 26, "none", "warning after a habit part")
check("<2027-04-30 14:54 +9d/1y -5m>", 19, "rep_number", "repeater with a habit part")

-- Emacs reads the `.` of a `.+` cookie right after the date as a weekday.
check("<2026-05-04 .+1w>", 12, "day", "dot cookie: the dot")
check("<2026-05-04 .+1w>", 13, "day", "dot cookie: after the dot")
check("<2026-05-04 .+1w>", 14, "none", "dot cookie: the number")

-- No time and no weekday: every later column is the day.
check("<2026-05-04 +1w>", 13, "day", "weekday-less cookie")
check("<2026-05-04>", 9, "day", "date only")
check("<2026-05-04 10:00>", 13, "hour", "weekday-less time")

-- A single-digit hour.
check("<2024-02-29 Thu 9:30>", 16, "hour", "single-digit hour")
check("<2024-02-29 Thu 9:30>", 18, "minute", "single-digit hour minute")

-- Recognition.
check("<2026-05-01 Fri +1d[wd]>", 17, "rep_number", "skip filter: repeater")
check("<2026-05-01 Fri +1d[wd]>", 21, "none", "skip filter: inside")
check("<2026-05-01 Fri +1d[wd]>", 23, "bracket", "skip filter: close")
check("[2026-05-01 Fri +1d[wd]]", 23, "bracket", "inactive skip filter: close")
check("<2026-05-04 Mon 09:30-10:45 +1w/2w -3d>", 29, "rep_number", "long rest")
check("[2026-05-04 Mon foo <2026-05-05 Tue>", 29, "day", "unclosed outer stamp")
check("<2026-05-04 Mon>--<2026-05-06 Wed>", 16, "nil", "range dash")
check("<2026-05-04 Mon>--<2026-05-06 Wed>", 15, "bracket", "range first close")
check("<2026-05-04 Mon>--<2026-05-06 Wed>", 18, "bracket", "range second open")
check("<2026-05-04 Mon> x", 16, "nil", "after the close")
check("<2026-05-04 Mon]", 3, "nil", "mixed brackets")

do
  local p = at.find("[2026-05-04 Mon foo <2026-05-05 Tue>", 29)
  if not (p and p.o == 20) then
    failures = failures + 1
    io.stderr:write("FAIL unclosed outer stamp: inner stamp not found\n")
  end
end

if failures > 0 then
  error(failures .. " failure(s)")
end
print("timestamp_at_test: PASS")
