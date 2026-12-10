-- tests/calendar_typed_entry_test.lua
-- Run via: nvim --headless -l tests/calendar_typed_entry_test.lua
--
-- Typed entry in the calendar picker (`i`): the answer moves the
-- selection and the time field, <CR> confirms only a readable answer,
-- <Esc> returns to the grid, and closing the input cancels the pick.

local root = vim.fn.getcwd()
dofile(root .. "/tests/_bootstrap.lua")

local calendar = require("organ.calendar")

local fails = 0
local function check(label, ok, detail)
  if ok then
    print("PASS  " .. label)
  else
    fails = fails + 1
    print("FAIL  " .. label .. (detail and ("  -- " .. tostring(detail)) or ""))
  end
end

local function feed(keys)
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), "x", false)
end

-- Open a picker; returns its buffer and a table the callback fills.
local function open(opts)
  local got = { called = false }
  local buf = calendar.pick(opts, function(iso, time)
    got.called, got.iso, got.time = true, iso, time
  end)
  return buf, got
end

local function type_answer(buf, answer)
  calendar._open_input(buf)
  local ibuf = vim.api.nvim_get_current_buf()
  vim.api.nvim_buf_set_lines(ibuf, 0, 1, false, { answer })
  return ibuf
end

local function today_plus(days)
  local t = os.date("*t")
  return os.date(
    "%Y-%m-%d",
    os.time({ year = t.year, month = t.month, day = t.day + days, hour = 12 })
  )
end

-- 1. The picker starts on the initial date; a typed relative answer
-- counts from it and keeps the prefilled time.
do
  local buf, got = open({ initial = "2026-05-01", time = true, prefill_time = { start = "08:00" } })
  check("starts on the initial date", vim.b[buf].organ_calendar.selected_iso == "2026-05-01")
  type_answer(buf, "++3")
  feed("<CR>")
  check("++3 counts from the initial date", got.iso == "2026-05-04", got.iso)
  check("the prefilled time is kept", got.time and got.time.start == "08:00", vim.inspect(got.time))
end

-- 2. A typed time sets the time field, with its range end.
do
  local buf, got = open({ initial = "2026-05-01", time = true })
  type_answer(buf, "++1 9:00-10:30")
  feed("<CR>")
  check(
    "a typed range sets the time field",
    got.iso == "2026-05-02"
      and got.time
      and got.time.start == "09:00"
      and got.time.finish == "10:30",
    vim.inspect(got)
  )
end

-- 3. An unreadable answer is not confirmed; the input stays.
do
  local buf, got = open({ initial = "2026-05-01", time = true })
  local ibuf = type_answer(buf, "tomorrow")
  feed("<CR>")
  check("an unreadable answer is not confirmed", not got.called)
  check("the input stays open", vim.api.nvim_buf_is_valid(ibuf))
  vim.api.nvim_buf_delete(ibuf, { force = true })
  vim.wait(100, function()
    return got.called
  end)
  check("closing the input cancels the pick", got.called and got.iso == nil, vim.inspect(got))
  check("the calendar is closed too", not vim.api.nvim_buf_is_valid(buf))
end

-- 4. <Esc> returns to the grid with the last readable selection.
do
  local buf, got = open({ initial = "2026-05-01", time = true })
  local ibuf = type_answer(buf, "++5")
  vim.api.nvim_exec_autocmds("TextChanged", { buffer = ibuf })
  vim.api.nvim_set_current_buf(ibuf)
  feed("<Esc>")
  check("<Esc> closes the input", not vim.api.nvim_buf_is_valid(ibuf))
  check(
    "the selection follows the answer",
    vim.b[buf].organ_calendar.selected_iso == "2026-05-06",
    vim.b[buf].organ_calendar.selected_iso
  )
  calendar._confirm(buf)
  check("<CR> in the grid confirms its selection", got.iso == "2026-05-06", got.iso)
end

-- 5. After a grid move the grid position is the default; typed fields win.
do
  local buf, got = open({ initial = "2026-05-01", time = true })
  vim.b[buf].organ_calendar = calendar._move_selection(vim.b[buf].organ_calendar, 7)
  type_answer(buf, "++1")
  feed("<CR>")
  check("++1 counts from the grid position", got.iso == "2026-05-09", got.iso)
  buf, got = open({ initial = "2026-05-01", time = true })
  vim.b[buf].organ_calendar = calendar._move_selection(vim.b[buf].organ_calendar, 7)
  type_answer(buf, "+0")
  feed("<CR>")
  check("+0 is today whatever the grid", got.iso == today_plus(0), got.iso)
end

-- 5b. An absolute typed field wins over a moved grid; the grid gives the
-- fields the answer leaves out.
do
  local buf, got = open({ initial = "2026-05-01", time = true })
  vim.b[buf].organ_calendar = calendar._move_selection(vim.b[buf].organ_calendar, 40)
  type_answer(buf, "jun 3")
  feed("<CR>")
  check("typed month and day win over the grid", got.iso and got.iso:sub(6) == "06-03", got.iso)
end

-- 5c. An answer without a time leaves the time field as typing began,
-- not as an earlier answer set it.
do
  local buf, got = open({ initial = "2026-05-01", time = true, prefill_time = { start = "08:00" } })
  calendar._open_input(buf)
  calendar._apply_answer(buf, "fri 15:00")
  calendar._apply_answer(buf, "fri")
  calendar._confirm(buf)
  check(
    "the prefilled time comes back",
    got.time and got.time.start == "08:00",
    vim.inspect(got.time)
  )
  buf, got = open({ initial = "2026-05-01", time = true })
  calendar._open_input(buf)
  calendar._apply_answer(buf, "9am")
  calendar._apply_answer(buf, "")
  calendar._confirm(buf)
  check("no time comes back as none", got.time == nil, vim.inspect(got.time))
end

-- 5d. After <Esc>, typing again counts from the date on screen.
do
  local buf, got = open({ initial = "2026-05-01", time = true })
  local ibuf = type_answer(buf, "++3")
  vim.api.nvim_exec_autocmds("TextChanged", { buffer = ibuf })
  vim.api.nvim_set_current_buf(ibuf)
  feed("<Esc>")
  calendar._open_input(buf)
  check(
    "reopening keeps the selection",
    vim.b[buf].organ_calendar.selected_iso == "2026-05-04",
    vim.b[buf].organ_calendar.selected_iso
  )
  vim.api.nvim_buf_set_lines(vim.api.nvim_get_current_buf(), 0, 1, false, { "++1" })
  feed("<CR>")
  check("++1 counts from the date on screen", got.iso == "2026-05-05", got.iso)
end

-- 5e. Without a date to change, the default is now, as Emacs's.
do
  local before = os.time()
  local buf, got = open({ time = true })
  type_answer(buf, "+2h")
  feed("<CR>")
  local after = os.time()
  -- Two hours on the wall clock, as the date reader adds them.
  local function hm(t)
    local d = os.date("*t", t)
    d.hour, d.sec, d.isdst = d.hour + 2, 0, nil
    return os.date("%Y-%m-%d %H:%M", os.time(d))
  end
  local want = { [hm(before)] = true, [hm(after)] = true }
  local have = got.iso and got.time and (got.iso .. " " .. got.time.start)
  check("+2h counts from now", have and want[have], tostring(have))
end

-- 6. The schedule prefill reads the time past a cookie.
do
  local parse = require("organ.schedule")._parse_ts_time
  local p = parse("<2026-05-01 Fri 08:00-09:00 ++1w -2d>")
  check("range before cookies", p and p.start == "08:00" and p.finish == "09:00", vim.inspect(p))
  p = parse("<2026-05-01 Fri 08:00 +1w>")
  check("time before a cookie", p and p.start == "08:00" and p.finish == nil, vim.inspect(p))
  check("no time", parse("<2026-05-01 Fri +1w>") == nil)
end

if fails > 0 then
  print(("\n%d check(s) failed"):format(fails))
  os.exit(1)
end
print("\ncalendar typed entry: all checks passed")
