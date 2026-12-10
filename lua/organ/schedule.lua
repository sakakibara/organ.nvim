-- lua/organ/schedule.lua
-- :Org schedule and :Org deadline — set/update planning timestamps.
-- Matches Emacs C-c C-s / C-c C-d.

local M = {}

-- Build an org active timestamp string from an ISO date and optional
-- time_info ({ start = "HH:MM", finish = "HH:MM"? } or nil):
--   nil                       -> <YYYY-MM-DD Day>
--   { start }                 -> <YYYY-MM-DD Day HH:MM>
--   { start, finish }         -> <YYYY-MM-DD Day HH:MM-HH:MM>
local function format_active_ts(iso, time_info)
  local y, mo, d = iso:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
  if not y then
    return nil
  end
  local t = os.time({ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = 12 })
  local wd = os.date("%a", t) -- Mon / Tue / Wed …
  local time_str = ""
  if time_info and time_info.start then
    time_str = " " .. time_info.start
    if time_info.finish then
      time_str = time_str .. "-" .. time_info.finish
    end
  end
  return string.format("<%s %s%s>", iso, wd, time_str)
end

-- Extract the existing <…> timestamp string for `kind` from a planning line,
-- or nil if absent. Used by the LOGBOOK reschedule hook.
local function existing_ts(line, kind)
  return line:match(kind .. ":%s*(<[^>]*>)")
end

-- Parse the time component of an org timestamp string into a prefill
-- table { start = "HH:MM", finish = "HH:MM"? } or nil (date-only).
local function parse_ts_time(ts)
  if not ts then
    return nil
  end
  local s, e = ts:match("^<%d%d%d%d%-%d%d%-%d%d[^%d>]* (%d%d?:%d%d)%-(%d%d?:%d%d)")
  if s then
    return { start = s, finish = e }
  end
  local single = ts:match("^<%d%d%d%d%-%d%d%-%d%d[^%d>]* (%d%d?:%d%d)")
  if single then
    return { start = single }
  end
  return nil
end
M._parse_ts_time = parse_ts_time

-- Repeater / warning cookie of a timestamp (`+1w`, `.+1d/3d`, `++1w -2d`,
-- `-2d`), matched the way Emacs `org--deadline-or-schedule` does.
local function planning_cookie(ts)
  if not ts then
    return nil
  end
  local s, e = ts:find("[%.%+%-]+%d+[hdwmy]")
  if not s then
    return nil
  end
  local _, e2 = ts:find("^[/ ][%-%+]?%d+[hdwmy]", e + 1)
  return ts:sub(s, e2 or e)
end

-- Insert or update a SCHEDULED/DEADLINE keyword on the planning line and
-- drop CLOSED, as Emacs `org--deadline-or-schedule` does.
-- kind    = "SCHEDULED" | "DEADLINE"
-- date_str = iso string "YYYY-MM-DD"
local function _set_planning(bufnr, hl_line, kind, date_str, time_info)
  local ts = format_active_ts(date_str, time_info)
  if not ts then
    require("organ.notify").error("organ: invalid date: " .. tostring(date_str))
    return
  end

  local cfg = (require("organ.buf_config").read(nil, "todo") or {})
  local policy_key = kind == "DEADLINE" and "log_redeadline" or "log_reschedule"
  local policy = cfg[policy_key]
  local verb = kind == "DEADLINE" and "New deadline" or "Rescheduled"

  -- Snapshot the previous value for the optional LOGBOOK note.
  local pl_lines = require("organ.element").planning_lines(bufnr, hl_line - 1)
  local old_ts
  do
    local row = pl_lines[kind:lower()]
    if row then
      local line = vim.api.nvim_buf_get_lines(bufnr, row - 1, row, false)[1] or ""
      old_ts = existing_ts(line, kind)
    end
  end

  local cookie = planning_cookie(old_ts)
  if cookie then
    ts = ts:sub(1, -2) .. " " .. cookie .. ">"
  end

  local section = require("organ.section")
  section.set_planning(bufnr, hl_line - 1, kind, ts)
  section.set_planning(bufnr, hl_line - 1, "CLOSED", nil)

  -- LOGBOOK note (only for true CHANGES; first-time schedule with no prior
  -- value bypasses the log to avoid noise — Emacs parity).
  if old_ts and (policy == "time" or policy == "note") then
    require("organ.logbook").write_planning_change(bufnr, hl_line, policy, verb, old_ts)
  end
end

-- Set `kind` on the headline holding `opts.line`: from `opts.date`
-- (with `opts.time`), from the date-prompt answer `opts.spec`, or through
-- the calendar picker, which starts on the existing stamp's date and
-- time.
local function set_planning_kw(kind, opts)
  opts = opts or {}
  local bufnr = opts.bufnr or vim.api.nvim_get_current_buf()
  local line = opts.line or vim.fn.line(".")
  local structure = require("organ.structure")
  local hl = structure._find_containing_headline(bufnr, line)
  if not hl then
    require("organ.notify").warn("not on a headline")
    return
  end
  if opts.date then
    _set_planning(bufnr, hl.line, kind, opts.date, opts.time)
    return
  end
  local old
  do
    local pl_lines = require("organ.element").planning_lines(bufnr, hl.line - 1)
    local row = pl_lines[kind:lower()]
    if row then
      old = existing_ts(vim.api.nvim_buf_get_lines(bufnr, row - 1, row, false)[1] or "", kind)
    end
  end
  local prefill = parse_ts_time(old)
  local initial = old and old:match("^<(%d%d%d%d%-%d%d%-%d%d)")
  if initial and tonumber(initial:sub(1, 4)) < 1900 then
    if opts.spec then
      require("organ.notify").warn(
        "cannot read a date against " .. initial .. ": dates before 1900 are refused"
      )
      return
    end
    -- The picker cannot show such a date; it starts on today.
    initial, prefill = nil, nil
  end
  if opts.spec then
    local default
    if initial then
      local h, mi = (prefill and prefill.start or "0:00"):match("^(%d+):(%d+)$")
      default = os.time({
        year = tonumber(initial:sub(1, 4)),
        month = tonumber(initial:sub(6, 7)),
        day = tonumber(initial:sub(9, 10)),
        hour = tonumber(h),
        min = tonumber(mi),
        sec = 0,
      })
    end
    local r = require("organ.date_read").parse(opts.spec, os.time(), default)
    if not r then
      require("organ.notify").warn("unrecognised date: " .. opts.spec)
      return
    end
    local time_info = prefill
    if r.with_time then
      time_info = { start = os.date("%H:%M", r.time), finish = r.end_hm }
    end
    _set_planning(bufnr, hl.line, kind, os.date("%Y-%m-%d", r.time), time_info)
    return
  end
  require("organ.calendar").pick({
    title = kind == "DEADLINE" and "Deadline" or "Schedule",
    time = true,
    prefill_time = prefill,
    initial = initial,
  }, function(iso, time_info)
    if not iso then
      return
    end
    _set_planning(bufnr, hl.line, kind, iso, time_info)
  end)
end

-- Public: set SCHEDULED timestamp.  `opts.bufnr` and `opts.line`
-- default to the current buffer + cursor line.  `opts.date`
-- ("YYYY-MM-DD", with optional `opts.time`) skips the picker, the way
-- `org-agenda-schedule` does when it is handed a date; `opts.spec` is a
-- date-prompt answer read against the existing stamp.
function M.set_schedule(opts)
  return set_planning_kw("SCHEDULED", opts)
end

-- Public: set DEADLINE timestamp; options as `set_schedule`.
function M.set_deadline(opts)
  return set_planning_kw("DEADLINE", opts)
end

-- Expose helper for tests.
M._set_planning = _set_planning
M._format_active_ts = format_active_ts

M.commands = {
  schedule = {
    fn = function(cmd)
      local spec = cmd and cmd.args and vim.trim(cmd.args) or ""
      M.set_schedule({ spec = spec ~= "" and spec or nil })
    end,
    desc = "Set/update SCHEDULED: timestamp on the headline at cursor (Emacs C-c C-s)",
  },
  deadline = {
    fn = function(cmd)
      local spec = cmd and cmd.args and vim.trim(cmd.args) or ""
      M.set_deadline({ spec = spec ~= "" and spec or nil })
    end,
    desc = "Set/update DEADLINE: timestamp on the headline at cursor (Emacs C-c C-d)",
  },
}

return M
