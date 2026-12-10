local M = {}

local obuf = require("organ.buf")
-- The diary sexp stamp `<%%(...)>` containing 0-based `col`, if any.
local function in_diary_sexp(line_text, col)
  local pos = 1
  while true do
    local s = line_text:find("<%%(", pos, true)
    if not s then
      return false
    end
    -- org-element's diary timestamp: `<%%(SEXP)` with a non-empty SEXP and
    -- any text, ending at the first `>` (or `]`, where its value stops).
    local e = line_text:find("[%]>]", s + 4)
    if not e then
      return false
    end
    local diary = line_text:sub(s, e):match("^<%%%%%([^>%]]+%)[^>%]]*[%]>]$")
    if diary and col + 1 >= s and col + 1 <= e then
      return true
    end
    pos = s + 1
  end
end

-- Shift the timestamp at the cursor; false when there is none.
local function _adjust_date(bufnr, lnum, line_text, col, direction, count)
  local cfg = require("organ.buf_config").read(nil, "timestamp") or {}
  local steps = cfg.rounding_minutes or { 0, 5 }
  local ie = require("organ.buf_config").read(nil, "inline_edit") or {}
  local n = math.max(count, 1) * (direction == "inc" and 1 or -1)
  local r = require("organ.timestamp_shift").shift(line_text, col, n, count > 0, {
    rounding = steps[2],
    overflow = ie.month_overflow == true,
  })
  if not r then
    return false
  end
  if r.line ~= line_text then
    local a = 1
    while a <= #line_text and line_text:byte(a) == r.line:byte(a) do
      a = a + 1
    end
    local ze, zn = #line_text, #r.line
    while ze >= a and zn >= a and line_text:byte(ze) == r.line:byte(zn) do
      ze, zn = ze - 1, zn - 1
    end
    obuf.set_text(bufnr, lnum - 1, a - 1, lnum - 1, ze, { r.line:sub(a, zn) })
  end
  vim.api.nvim_win_set_cursor(0, { lnum, r.col })
  if r.message then
    require("organ.notify")[r.warn and "warn" or "info"](r.message)
  end
  return true
end

-- Find a priority cookie [#X] on a headline line, or detect cursor in title region.
-- Returns:
--   { has_cookie = true, start_col, end_col, letter = "A" }  if cursor on cookie
--   { has_cookie = false, insert_col = N }                    if cursor in headline title region
--   nil                                                       otherwise
local function find_priority_at(line_text, col)
  local stars = line_text:match("^(%*+) ")
  if not stars then
    return nil
  end
  local headline_start = #stars + 1 -- col of first non-star, 0-based
  if col < headline_start then
    return nil
  end

  -- Find existing cookie.
  local s, e = line_text:find("%[#[A-Z]%]")
  if s then
    -- Allow cursor anywhere from '[' through the space after ']' (inclusive).
    local match_end = e
    if line_text:sub(e + 1, e + 1) == " " then
      match_end = e + 1
    end
    if col + 1 >= s and col + 1 <= match_end then
      local letter = line_text:sub(s + 2, s + 2)
      return { has_cookie = true, start_col = s - 1, end_col = e, letter = letter }
    end
  end

  -- Cursor in title region (past any TODO keyword). If cursor is on the TODO
  -- keyword itself, return nil so the TODO branch can handle it.
  -- Find insertion point: after stars + space + (optional) TODO keyword + space.
  local todo_seq = (require("organ.buf_config").read(nil, "todo") or {}).sequence or {}
  local prefix_len = headline_start -- 0-based col of first body char (after "* ")
  local body = line_text:sub(headline_start + 1) -- text after "* " (1-based sub)
  local first = body:match("^(%S+)")
  for _, k in ipairs(todo_seq) do
    if k == first then
      -- Cursor is on the TODO keyword itself: let TODO branch handle it.
      local kw_start = headline_start -- 0-based col where keyword starts
      local kw_end = headline_start + #first -- exclusive
      if col >= kw_start and col < kw_end then
        return nil
      end
      prefix_len = headline_start + #first + 1 -- past stars, space, todo, space
      break
    end
  end
  return { has_cookie = false, insert_col = prefix_len }
end

-- Public: set the priority cookie on a headline line directly.
-- `letter` is "A"/"B"/"C" or nil to clear the cookie. Inserts a new
-- cookie if absent, replaces if present, removes (with trailing space)
-- when letter is nil and a cookie exists. No-op if `lnum` isn't a
-- headline.
function M.set_priority(bufnr, lnum, letter)
  local line = vim.api.nvim_buf_get_lines(bufnr, lnum - 1, lnum, false)[1] or ""
  if not line:match("^%*+ ") then
    return
  end
  local s, e = line:find("%[#[A-Z]%]")
  if s then
    if letter then
      obuf.set_text(bufnr, lnum - 1, s - 1, lnum - 1, e, { "[#" .. letter .. "]" })
    else
      local end_col = e
      if line:sub(e + 1, e + 1) == " " then
        end_col = e + 1
      end
      obuf.set_text(bufnr, lnum - 1, s - 1, lnum - 1, end_col, { "" })
    end
    return
  end
  if not letter then
    return
  end
  local stars = line:match("^(%*+)") or ""
  local insert_col = #stars + 1 -- byte after "* "
  local body = line:sub(insert_col + 1)
  local first = body:match("^(%S+)")
  local todo_seq = (require("organ.buf_config").read(nil, "todo") or {}).sequence or {}
  for _, k in ipairs(todo_seq) do
    if k == first then
      insert_col = insert_col + #first + 1
      break
    end
  end
  obuf.set_text(bufnr, lnum - 1, insert_col, lnum - 1, insert_col, { "[#" .. letter .. "] " })
end

-- Cycle: raise = A → A, B → A, C → B, none → A. Lower = A → B, B → C, C → none, none → C.
-- Resolve the configured priority range. Defaults to A..C / B (Emacs
-- defaults). Override via config.priority.{highest, lowest, default}.
-- Honors any single uppercase letter (or digit, as Emacs allows).
local function priority_range()
  local cfg = (require("organ.buf_config").read(nil, "priority") or {})
  return cfg.highest or "A", cfg.lowest or "C", cfg.default or "B"
end

-- Step the priority letter by `delta` (1 → next-higher = closer to
-- highest; -1 → next-lower = closer to lowest, then nil). Returns
-- the new letter or nil to clear.
local function step_priority(cur, delta)
  local hi, lo, def = priority_range()
  if not cur then
    -- No priority cookie.  By default, raise → highest, lower →
    -- lowest (mirrors Emacs's `org-priority-up` / `org-priority-down`
    -- terminal behavior).  When `priority.start_cycle_with_default
    -- = true` (Emacs `org-priority-start-cycle-with-default`), the
    -- first cycle adds the DEFAULT priority instead — useful when
    -- "raise" should mean "add a priority cookie" before pinning to
    -- highest.
    local cfg = (require("organ.buf_config").read(nil, "priority") or {})
    if cfg.start_cycle_with_default then
      return def
    end
    if delta > 0 then
      return hi
    end
    return lo
  end
  local cur_b = string.byte(cur)
  local hi_b, lo_b = string.byte(hi), string.byte(lo)
  -- "Higher priority" = letter closer to `highest` (which has the
  -- LOWER ASCII value when range is alphabetical A..C; matches Emacs).
  -- Compute direction: if hi_b < lo_b, raising decreases byte; vice versa.
  local raise_step = (hi_b < lo_b) and -1 or 1
  local next_b = cur_b + (delta > 0 and raise_step or -raise_step)
  -- Clamp / clear.
  if delta > 0 and ((hi_b < lo_b and next_b < hi_b) or (hi_b > lo_b and next_b > hi_b)) then
    return hi -- already at highest, stay
  end
  if delta < 0 and ((hi_b < lo_b and next_b > lo_b) or (hi_b > lo_b and next_b < lo_b)) then
    return nil -- past lowest → clear
  end
  return string.char(next_b)
end

function M.raise_priority(bufnr, lnum)
  local line = vim.api.nvim_buf_get_lines(bufnr, lnum - 1, lnum, false)[1] or ""
  local cur = line:match("%[#([A-Z])%]")
  local nxt = step_priority(cur, 1)
  if nxt == cur then
    return
  end -- already at highest, no change
  return M.set_priority(bufnr, lnum, nxt)
end

function M.lower_priority(bufnr, lnum)
  local line = vim.api.nvim_buf_get_lines(bufnr, lnum - 1, lnum, false)[1] or ""
  local cur = line:match("%[#([A-Z])%]")
  local nxt = step_priority(cur, -1)
  return M.set_priority(bufnr, lnum, nxt)
end

M._step_priority = step_priority
M._priority_range = priority_range

-- inc walks toward the lowest priority and then clears the cookie;
-- dec walks toward the highest and clears from there.
local function _cycle_priority(bufnr, lnum, range, direction)
  local hi, lo = priority_range()
  if range.has_cookie then
    local next_letter
    if direction == "inc" then
      next_letter = step_priority(range.letter, -1)
    elseif range.letter ~= hi then
      next_letter = step_priority(range.letter, 1)
    end
    M.set_priority(bufnr, lnum, next_letter)
  else
    local letter = direction == "inc" and hi or lo
    obuf.set_text(
      bufnr,
      lnum - 1,
      range.insert_col,
      lnum - 1,
      range.insert_col,
      { "[#" .. letter .. "] " }
    )
  end
end

--- `count` is the typed count (0 or nil when none); only a timestamp
--- shift uses it.
function M.dispatch(direction, count)
  count = count or 0
  local bufnr = vim.api.nvim_get_current_buf()
  local lnum = vim.fn.line(".")
  local col = vim.fn.col(".") - 1
  local line_text = vim.api.nvim_buf_get_lines(bufnr, lnum - 1, lnum, false)[1] or ""

  -- 1. Date
  if in_diary_sexp(line_text, col) then
    require("organ.notify").warn("Cannot shift a diary sexp timestamp")
    return
  end
  if _adjust_date(bufnr, lnum, line_text, col, direction, count) then
    return
  end

  -- 2. Priority — only when the cursor is ON an existing `[#X]`
  -- cookie.  Title-region cursor (no cookie) falls through to TODO
  -- cycling so `<C-a>` on a heading without a priority advances the
  -- TODO state rather than silently inserting a `[#A]` ahead of the
  -- title.  Use `:Org set_property` (or a keymap that wraps
  -- inline_edit.set_priority) to insert a cookie deliberately.
  local prio_range = find_priority_at(line_text, col)
  if prio_range and prio_range.has_cookie then
    return _cycle_priority(bufnr, lnum, prio_range, direction)
  end

  -- 3. TODO cycling on a headline.  Cursor anywhere on the headline
  -- line counts (matches Emacs `S-Right` / `S-Left`); the narrow
  -- `detect_todo_at` check would only trigger on the TODO keyword
  -- itself, leaving title-region clicks with no action.
  if line_text:match("^%*+ ") then
    local todo = require("organ.todo")
    if direction == "inc" then
      return todo.cycle(bufnr, lnum)
    end
    return todo.cycle_back(bufnr, lnum)
  end

  -- 4. Fallback (in priority order):
  --   a. user-supplied callback (`fallback_increment` / `fallback_decrement`)
  --   b. dial.nvim's augend dispatcher if installed (so semantic
  --      types like booleans / weekdays / aliases work)
  --   c. Vim's native <C-a> / <C-x>
  local cfg = (require("organ.buf_config").read(nil, "inline_edit") or {})
  local fb = direction == "inc" and cfg.fallback_increment or cfg.fallback_decrement
  if type(fb) == "function" then
    return fb()
  end
  local has_dial, dial_map = pcall(require, "dial.map")
  if has_dial and cfg.use_dial ~= false then
    -- dial.map.inc_normal() / dec_normal() returns the key sequence
    -- to feed; it is not safe to splice into `:normal!`.  Feed it via
    -- nvim_feedkeys with the "n" remap-no flag so dial's <Cmd>...<CR>
    -- form runs.
    local keys = direction == "inc" and dial_map.inc_normal() or dial_map.dec_normal()
    if keys and keys ~= "" then
      vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), "n", false)
    end
    return
  end
  local key = direction == "inc" and "<C-a>" or "<C-x>"
  vim.cmd("normal! " .. vim.api.nvim_replace_termcodes(key, true, false, true))
end

M.commands = {
  increment = {
    fn = function()
      M.dispatch("inc")
    end,
    desc = "Increment the number / TODO state / priority / date at cursor",
  },
  decrement = {
    fn = function()
      M.dispatch("dec")
    end,
    desc = "Decrement the number / TODO state / priority / date at cursor",
  },
}

return M
