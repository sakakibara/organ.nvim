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
