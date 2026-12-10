-- tests/inline_edit_date_test.lua
-- Run via: nvim --headless -l tests/inline_edit_date_test.lua

local root = vim.fn.getcwd()
dofile(root .. "/tests/_bootstrap.lua")

local inline = require("organ.inline_edit")

local function mk_buf(lines)
  local b = vim.api.nvim_create_buf(false, true)
  vim.bo[b].filetype = "org"
  vim.api.nvim_buf_set_lines(b, 0, -1, false, lines)
  return b
end

local function get_line(b, n)
  return vim.api.nvim_buf_get_lines(b, n - 1, n, false)[1]
end

local function press_at(b, line, col, direction, count)
  vim.api.nvim_set_current_buf(b)
  vim.api.nvim_win_set_cursor(0, { line, col })
  inline.dispatch(direction, count)
end

local function assert_eq(a, b, msg)
  if a ~= b then
    error((msg or "") .. " expected " .. tostring(b) .. " got " .. tostring(a))
  end
end

-- Day inc/dec.
do
  local b = mk_buf({ "* TODO X", "  SCHEDULED: <2026-04-26 Sun>" })
  -- Cursor on "26" (zero-based col 22: "  SCHEDULED: <" is 14 chars, then "2026-04-" is 8 more = col 22).
  press_at(b, 2, 22, "inc")
  assert_eq(get_line(b, 2), "  SCHEDULED: <2026-04-27 Mon>", "day +1, weekday recomputed")
  press_at(b, 2, 22, "dec")
  assert_eq(get_line(b, 2), "  SCHEDULED: <2026-04-26 Sun>", "day -1")
end

-- Month inc rolls year on Dec.
do
  local b = mk_buf({ "  <2026-12-15>" })
  -- Cursor on "12" (col 8).
  press_at(b, 1, 8, "inc")
  assert_eq(get_line(b, 1), "  <2027-01-15 Fri>", "month rollover into next year, weekday added")
end

-- Month inc clamps day to last day of new month.
do
  local b = mk_buf({ "  <2026-01-31>" })
  press_at(b, 1, 8, "inc") -- on month "01"
  assert_eq(get_line(b, 1), "  <2026-02-28 Sat>", "Jan-31 +month -> Feb-28 (2026 not leap)")
end

-- Year inc / Feb 29 clamp.
do
  local b = mk_buf({ "  <2024-02-29>" }) -- 2024 leap
  press_at(b, 1, 5, "inc") -- on year "2024"
  assert_eq(get_line(b, 1), "  <2025-02-28 Fri>", "year +1 clamps Feb 29 to Feb 28 (2025 not leap)")
end

-- Hour +1 carries into the next day (Emacs `org-timestamp-change`).
do
  local b = mk_buf({ "  <2026-04-26 Sun 23:30>" })
  press_at(b, 1, 19, "inc") -- on hour "23"
  assert_eq(get_line(b, 1), "  <2026-04-27 Mon 00:30>", "hour 23 -> 00 next day")
end

-- Hour -1 at 00:xx borrows from the previous day.
do
  local b = mk_buf({ "  <2024-01-01 Mon 00:00>" })
  press_at(b, 1, 18, "dec")
  assert_eq(get_line(b, 1), "  <2023-12-31 Sun 23:00>", "hour 00 -> 23 previous day")
end

-- A minute shift without a count steps to the next multiple of 5
-- (`org-time-stamp-rounding-minutes`); with a count it steps by the count.
do
  local b = mk_buf({ "  <2026-04-26 Sun 23:30>" })
  press_at(b, 1, 22, "inc") -- on minute "30"
  assert_eq(get_line(b, 1), "  <2026-04-26 Sun 23:35>", "minute up one step")
  b = mk_buf({ "  <2026-05-04 Mon 09:31>" })
  press_at(b, 1, 21, "dec")
  assert_eq(get_line(b, 1), "  <2026-05-04 Mon 09:30>", "minute down rounds up first")
  b = mk_buf({ "  <2026-05-04 Mon 09:31>" })
  press_at(b, 1, 21, "inc", 3)
  assert_eq(get_line(b, 1), "  <2026-05-04 Mon 09:34>", "a count steps by the count")
end

-- A count multiplies every unit.
do
  local b = mk_buf({ "<2026-05-04 Mon 09:30-10:45 +1w -2d>" })
  press_at(b, 1, 1, "inc", 3)
  assert_eq(get_line(b, 1), "<2029-05-04 Fri 09:30-10:45 +1w -2d>", "year count 3")
  b = mk_buf({ "<2026-05-04 Mon 09:30-10:45 +1w -2d>" })
  press_at(b, 1, 16, "inc", 3)
  assert_eq(get_line(b, 1), "<2026-05-04 Mon 12:30-13:45 +1w -2d>", "hour count 3 moves the end")
end

-- Separators and colons belong to the unit before them.
do
  local cases = {
    { 5, "<2027-05-04 Tue 09:30-10:45 +1w -2d>" },
    { 8, "<2026-06-04 Thu 09:30-10:45 +1w -2d>" },
    { 18, "<2026-05-04 Mon 10:30-11:45 +1w -2d>" },
    { 21, "<2026-05-04 Mon 09:35-10:50 +1w -2d>" },
    { 24, "<2026-05-04 Mon 09:30-11:45 +1w -2d>" },
    { 27, "<2026-05-04 Mon 09:30-10:46 +1w -2d>" },
  }
  for _, c in ipairs(cases) do
    local b = mk_buf({ "<2026-05-04 Mon 09:30-10:45 +1w -2d>" })
    press_at(b, 1, c[1], "inc")
    assert_eq(get_line(b, 1), c[2], "separator col " .. c[1])
  end
end

-- Cookies.
do
  local cases = {
    { 29, "inc", "<2026-05-04 Mon 09:30-10:45 +2w -2d>" },
    { 30, "inc", "<2026-05-04 Mon 09:30-10:45 +1m -2d>" },
    { 30, "dec", "<2026-05-04 Mon 09:30-10:45 +1d -2d>" },
    { 33, "inc", "<2026-05-04 Mon 09:30-10:45 +1w -3d>" },
    { 34, "inc", "<2026-05-04 Mon 09:30-10:45 +1w -2w>" },
  }
  for _, c in ipairs(cases) do
    local b = mk_buf({ "<2026-05-04 Mon 09:30-10:45 +1w -2d>" })
    press_at(b, 1, c[1], c[2])
    assert_eq(get_line(b, 1), c[3], "cookie col " .. c[1] .. " " .. c[2])
  end
  local b = mk_buf({ "<2026-05-04 Mon +1y>" })
  press_at(b, 1, 18, "inc", 2)
  assert_eq(get_line(b, 1), "<2026-05-04 Mon +1y>", "a unit past y stays y")
  b = mk_buf({ "<2026-05-04 Mon .+2d/3d>" })
  press_at(b, 1, 18, "inc")
  assert_eq(get_line(b, 1), "<2026-05-04 Mon .+2d/3d>", "a habit cookie is not edited")
  b = mk_buf({ "SCHEDULED: <2026-05-01 Fri +1d[wd]>" })
  press_at(b, 1, 23, "inc")
  assert_eq(get_line(b, 1), "SCHEDULED: <2026-05-02 Sat +1d[wd]>", "a skip filter is kept")
end

-- The bracket toggles active and inactive.
do
  local b = mk_buf({ "<2026-05-04 Mon 09:30>" })
  press_at(b, 1, 0, "inc", 5)
  assert_eq(get_line(b, 1), "[2026-05-04 Mon 09:30]", "open bracket toggles")
  press_at(b, 1, 21, "inc")
  assert_eq(get_line(b, 1), "<2026-05-04 Mon 09:30>", "close bracket toggles back")
end

-- A single-digit hour and end hour are read and written with two digits.
do
  local b = mk_buf({ "<2024-02-29 Thu 9:30>" })
  press_at(b, 1, 16, "inc")
  assert_eq(get_line(b, 1), "<2024-02-29 Thu 10:30>", "single-digit hour")
  b = mk_buf({ "<2026-05-04 Mon 9:30-9:45>" })
  press_at(b, 1, 18, "inc")
  assert_eq(get_line(b, 1), "<2026-05-04 Mon 09:35-09:50>", "single-digit end hour kept")
end

-- A CLOCK line's duration follows its stamps, signed.
do
  local b = mk_buf({ "CLOCK: [2026-05-04 Mon 09:30]--[2026-05-04 Mon 11:00] =>  1:30" })
  press_at(b, 1, 10, "inc")
  assert_eq(
    get_line(b, 1),
    "CLOCK: [2027-05-04 Tue 09:30]--[2026-05-04 Mon 11:00] => -8758:30",
    "clock year up"
  )
  b = mk_buf({ "CLOCK: [2026-05-04 Mon 09:30]--[2026-05-04 Mon 11:00] =>  1:30" })
  press_at(b, 1, 26, "inc")
  assert_eq(
    get_line(b, 1),
    "CLOCK: [2026-05-04 Mon 09:35]--[2026-05-04 Mon 11:00] =>  1:25",
    "clock start minute up"
  )
end

-- A diary sexp stamp is refused and left alone.
do
  local b = mk_buf({ "<%%(diary-float t 4 2)>" })
  press_at(b, 1, 5, "inc")
  assert_eq(get_line(b, 1), "<%%(diary-float t 4 2)>", "diary sexp unchanged")
end

-- Minute +1 carries into the hour, and through midnight into the day.
do
  local b = mk_buf({ "  <2024-01-01 Mon 10:59>" })
  press_at(b, 1, 21, "inc")
  assert_eq(get_line(b, 1), "  <2024-01-01 Mon 11:00>", "10:59 -> 11:00")
  local c = mk_buf({ "  [2024-01-01 Mon 23:59]" })
  press_at(c, 1, 21, "inc")
  assert_eq(get_line(c, 1), "  [2024-01-02 Tue 00:00]", "23:59 -> next day 00:00")
end

-- Time ranges: shifting the start moves the end by the same amount;
-- the end is shifted alone and wraps modulo 24h without touching the
-- date.
do
  local line = "<2024-01-01 Mon 10:00-12:00>"
  local b = mk_buf({ line })
  press_at(b, 1, 16, "inc") -- start hour
  assert_eq(get_line(b, 1), "<2024-01-01 Mon 11:00-13:00>", "start hour +1 shifts both")
  b = mk_buf({ line })
  press_at(b, 1, 19, "dec") -- start minute
  assert_eq(get_line(b, 1), "<2024-01-01 Mon 09:55-11:55>", "start minute down shifts both")
  b = mk_buf({ line })
  press_at(b, 1, 22, "inc") -- end hour
  assert_eq(get_line(b, 1), "<2024-01-01 Mon 10:00-13:00>", "end hour +1 shifts end only")
  b = mk_buf({ line })
  press_at(b, 1, 25, "inc") -- end minute
  assert_eq(get_line(b, 1), "<2024-01-01 Mon 10:00-12:01>", "end minute +1 shifts end only")
  b = mk_buf({ "<2024-01-01 Mon 10:00-12:59>" })
  press_at(b, 1, 26, "inc")
  assert_eq(get_line(b, 1), "<2024-01-01 Mon 10:00-13:00>", "end minute carries into end hour")
  b = mk_buf({ "<2024-01-01 Mon 10:00-23:59>" })
  press_at(b, 1, 26, "inc")
  assert_eq(get_line(b, 1), "<2024-01-01 Mon 10:00-00:00>", "end wraps without a day change")
  b = mk_buf({ "<2024-01-01 Mon 23:59-23:59>" })
  press_at(b, 1, 19, "inc")
  assert_eq(get_line(b, 1), "<2024-01-02 Tue 00:00-00:00>", "start carry moves the day")
  b = mk_buf({ "<2024-01-01 Mon 10:00-12:00>" })
  press_at(b, 1, 9, "inc") -- day
  assert_eq(get_line(b, 1), "<2024-01-02 Tue 10:00-12:00>", "day shift keeps the range")
end

-- Inactive timestamp brackets preserved.
do
  local b = mk_buf({ "  [2026-04-26 Sun]" })
  press_at(b, 1, 11, "inc") -- on day "26"
  assert_eq(get_line(b, 1), "  [2026-04-27 Mon]", "[ ] brackets preserved")
end

-- Repeater suffix preserved on day shift.
do
  local b = mk_buf({ "  <2026-04-26 Sun +1w>" })
  press_at(b, 1, 11, "inc")
  assert_eq(get_line(b, 1), "  <2026-04-27 Mon +1w>", "+1w repeater preserved")
end

-- Cursor on weekday name shifts day.
do
  local b = mk_buf({ "  <2026-04-26 Sun>" })
  press_at(b, 1, 15, "inc") -- on "Sun"
  assert_eq(get_line(b, 1), "  <2026-04-27 Mon>", "weekday position triggers day shift")
end

-- A `<%%` that opens no diary sexp does not block the stamp after it.
do
  local b = mk_buf({ "Use <%% in shell, due <2026-05-04 Mon>" })
  press_at(b, 1, 31, "inc")
  assert_eq(get_line(b, 1), "Use <%% in shell, due <2026-05-05 Tue>", "stray <%% ignored")
end

-- A diary sexp with any text after its sexp is still one.
for _, l in ipairs({ "<%%(diary-float t 4 2)x>", "<%%(diary-float t 4 2) >" }) do
  local b = mk_buf({ "* TODO foo " .. l })
  press_at(b, 1, 18, "inc")
  assert_eq(get_line(b, 1), "* TODO foo " .. l, "diary sexp refused: " .. l)
end

-- The cursor stays on the part it edits when a shift re-spaces the stamp.
do
  local b = mk_buf({ "<2024-01-01 Mon    +1d>" })
  press_at(b, 1, 20, "inc")
  assert_eq(get_line(b, 1), "<2024-01-01 Mon +2d>", "re-spaced")
  assert_eq(vim.api.nvim_win_get_cursor(0)[2], 17, "cursor on the cookie number")
  press_at(b, 1, 17, "inc")
  assert_eq(get_line(b, 1), "<2024-01-01 Mon +3d>", "second press edits the cookie")
  b = mk_buf({ "<2024-01-01 Mon   10:00-11:00>" })
  press_at(b, 1, 27, "inc")
  assert_eq(vim.api.nvim_win_get_cursor(0)[2], 25, "cursor on the end minute")
end

-- On a CLOCK line the earlier stamp is re-spaced too; the cursor stays.
do
  local b = mk_buf({ "CLOCK: [2026-12-10 Thu  10:00]--[2026-12-10 Thu 11:00] =>  1:00" })
  press_at(b, 1, 52, "inc")
  local col = vim.api.nvim_win_get_cursor(0)[2]
  assert_eq(col, 51, "cursor on the second stamp's minute")
  press_at(b, 1, col, "inc")
  assert_eq(
    get_line(b, 1),
    "CLOCK: [2026-12-10 Thu 10:00]--[2026-12-10 Thu 11:10] =>  1:10",
    "second press edits the minute"
  )
end

-- A `<%%(` that is no diary sexp as Org reads one leaves the stamp in it.
for _, c in ipairs({
  { "x <%%(foo)] [2026-12-10 Thu]>", "x <%%(foo)] [2026-12-11 Fri]>" },
  { "x <%%() [2026-12-10 Thu]>", "x <%%() [2026-12-11 Fri]>" },
}) do
  local b = mk_buf({ c[1] })
  press_at(b, 1, c[1]:find("10 Thu", 1, true), "inc")
  assert_eq(get_line(b, 1), c[2], "not a diary sexp: " .. c[1])
end

-- Dates before 1900 shift as dates, not as the system's error value.
do
  local b = mk_buf({ "<1800-01-01 Wed 10:00>" })
  press_at(b, 1, 9, "inc")
  assert_eq(get_line(b, 1), "<1800-01-02 Thu 10:00>", "pre-1900 day")
  press_at(b, 1, 6, "dec")
  assert_eq(get_line(b, 1), "<1799-12-02 Mon 10:00>", "pre-1900 month")
  press_at(b, 1, 20, "inc")
  assert_eq(get_line(b, 1), "<1799-12-02 Mon 10:05>", "pre-1900 minute")
  b = mk_buf({ "CLOCK: [1899-12-31 Sun 23:00]--[1900-01-01 Mon 01:00] =>  9:99" })
  press_at(b, 1, 27, "inc")
  assert_eq(
    get_line(b, 1),
    "CLOCK: [1899-12-31 Sun 23:05]--[1900-01-01 Mon 01:00] =>  1:55",
    "CLOCK across 1900"
  )
end

-- Under a zone whose history organ cannot read (a POSIX rule), a CLOCK
-- sum across 1900 still uses one offset for both stamps.
do
  local tz = vim.env.TZ
  vim.env.TZ = "XST3XDT,M3.2.0,M11.1.0"
  local got = require("organ.timestamp_shift").update_clock(
    "CLOCK: [1899-12-31 Sun 23:00]--[1900-01-01 Mon 01:00]"
  )
  vim.env.TZ = tz
  assert_eq(got, "CLOCK: [1899-12-31 Sun 23:00]--[1900-01-01 Mon 01:00] =>  2:00", "POSIX zone")
end

-- A shift past year 9999 is refused rather than writing a stamp nothing
-- reads back.
do
  local b = mk_buf({ "<9999-12-31 Fri>" })
  press_at(b, 1, 2, "inc")
  assert_eq(get_line(b, 1), "<9999-12-31 Fri>", "year 10000 refused")
  press_at(b, 1, 9, "inc")
  assert_eq(get_line(b, 1), "<9999-12-31 Fri>", "day into 10000 refused")
end

-- Each cookie is written with one space before it.
do
  local b = mk_buf({ "<2026-05-04  Mon  09:30  +1w  -2d>" })
  press_at(b, 1, 10, "inc")
  assert_eq(get_line(b, 1), "<2026-05-05 Tue 09:30 +1w -2d>", "cookie spacing")
end

-- `timestamp.rounding_minutes[2]` is the minute step without a count.
do
  local bc = require("organ.buf_config")
  local b = mk_buf({ "<2026-05-04 Mon 09:32>" })
  bc.set(b, "timestamp.rounding_minutes", { 0, 1 })
  press_at(b, 1, 20, "inc")
  assert_eq(get_line(b, 1), "<2026-05-04 Mon 09:33>", "a step of 1")
  bc.set(b, "timestamp.rounding_minutes", { 0, 15 })
  press_at(b, 1, 20, "inc")
  assert_eq(get_line(b, 1), "<2026-05-04 Mon 09:45>", "a step of 15 rounds first")
end

io.write("inline_edit date ok\n")
