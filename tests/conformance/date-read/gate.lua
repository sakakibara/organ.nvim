-- date-read gate: a differential fuzz of the date prompt's reader against
-- Emacs's `org-read-date` (see NORMALIZE.md).  Answers in organ's
-- grammar must read as Emacs reads them except in the classes below,
-- each an inventory ID; answers outside it must be refused.

local root = vim.fn.getcwd()
dofile(root .. "/tests/_bootstrap.lua")

local date_read = require("organ.date_read")

local SEEDS = { 1, 2, 3, 4, 5 }
local ITEMS = 3000

-- Each class is an inventory ID; the gate accepts a class only while
-- ids.tsv rules that ID in a way that allows a difference.
local CLASSES = {
  ["TD-91"] = true,
  ["TD-123"] = true,
  ["TD-126"] = true,
  ["TD-127"] = true,
  ["TD-128"] = true,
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

local MONTHS =
  { "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec" }
local MONTHS_LONG =
  { "january", "february", "march", "april", "june", "july", "august", "september" }
local DAYS = { "sun", "mon", "tue", "wed", "thu", "fri", "sat" }
local DAYS_LONG = { "sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday" }
local NOISE = {
  "tomorrow",
  "today",
  "now",
  "yesterday",
  "foo",
  "1 hour",
  "10:00 +1d",
  "fri+1",
  "13/45",
  "9:5",
  "+1x",
  "+++2",
  "2 3 4",
  "fri 15",
  "w60x",
}

local function pick(int, t)
  return t[int(1, #t)]
end

local function clock(int)
  local h = int(0, 23)
  local r = int(1, 6)
  if r == 1 then
    return string.format("%d:%02d", h, int(0, 59))
  elseif r == 2 then
    return string.format("%02d:%02d", h, int(0, 59))
  elseif r == 3 then
    return string.format("%d%s", int(1, 12), int(1, 2) == 1 and "am" or "pm")
  elseif r == 4 then
    return string.format("%d:%02d%s", int(1, 12), int(0, 59), int(1, 2) == 1 and "am" or "pm")
  elseif r == 5 then
    return string.format("%dh", h)
  end
  return string.format("%dh%02d", h, int(0, 59))
end

local function time_tok(int)
  local r = int(1, 8)
  if r == 1 then
    return clock(int) .. "-" .. clock(int)
  elseif r == 2 then
    return string.format("%d:%02d+%d:%02d", int(0, 20), int(0, 59), int(0, 3), int(0, 59))
  end
  return clock(int)
end

-- One answer and its label: "grammar", "noise" or an inventory ID.
local function answer(int)
  local r = int(1, 20)
  local maybe_time = function(s)
    if int(1, 3) == 1 then
      return s .. " " .. time_tok(int)
    end
    return s
  end
  if r == 1 then
    return pick(int, { "", "." }), "grammar"
  elseif r <= 5 then
    local sign = pick(int, { "+", "-", "++", "--", "+-", "-+", "" })
    local count = int(1, 3) == 1 and "" or tostring(int(0, 15))
    local unit
    if sign == "" then
      unit = int(1, 2) == 1 and pick(int, DAYS) or pick(int, DAYS_LONG)
    else
      unit = pick(int, { "", "d", "w", "m", "y", "h", pick(int, DAYS), pick(int, DAYS_LONG) })
    end
    if sign ~= "" and unit ~= "" and int(1, 12) == 1 then
      return maybe_time(sign .. count .. unit:upper()), "TD-123"
    end
    return maybe_time(sign .. count .. unit), "grammar"
  elseif r <= 9 then
    local y, m, d = int(1960, 2045), int(1, 12), int(1, 31)
    local forms = {
      string.format("%04d-%02d-%02d", y, m, d),
      string.format("%d-%d-%d", y % 100, m, d),
      string.format("%d-%d", m, d),
      string.format("%d/%d", m, d),
      string.format("%d/%d/%d", m, d, y % 100),
      string.format("%d/%d/%04d", m, d, y),
      string.format("%d.%d.%04d", d, m, y),
      string.format("%d.%d.", d, m),
      string.format("%04d%02d%02d", y, m, d),
    }
    if int(1, 15) == 1 then
      local old = int(1000, 1899)
      return maybe_time(pick(int, {
        string.format("%04d-%02d-%02d", old, m, d),
        string.format("%d/%d/%04d", m, d, old),
        string.format("%d.%d.%04d", d, m, old),
      })),
        "TD-128"
    end
    local k = int(1, #forms + 2)
    if k == #forms + 1 then
      return maybe_time(string.format("%d.%d.%d", d, m, y % 100)), "TD-123"
    elseif k == #forms + 2 then
      return maybe_time(string.format("%d.%d", d, m)), "TD-123"
    end
    return maybe_time(forms[k]), "grammar"
  elseif r <= 12 then
    local mon = int(1, 4) == 1 and pick(int, MONTHS_LONG) or pick(int, MONTHS)
    local forms = {
      mon,
      mon .. " " .. int(1, 31),
      int(1, 31) .. " " .. mon,
      mon .. " " .. int(1, 31) .. " " .. int(1960, 2045),
      mon .. " " .. int(1, 31) .. " " .. int(0, 99),
      mon .. " " .. int(0, 99),
      int(32, 99) .. " " .. mon,
      mon .. " " .. int(1900, 2045),
      int(1900, 2045) .. " " .. mon,
      mon .. " " .. (int(1, 2) == 1 and int(32, 99) or int(1900, 2045)) .. " " .. int(1, 31),
    }
    if int(1, 15) == 1 then
      return maybe_time(mon .. " " .. int(1000, 1899)), "TD-128"
    end
    return maybe_time(pick(int, forms)), "grammar"
  elseif r <= 14 then
    if int(1, 8) == 1 then
      -- Years a stamp cannot hold or mktime cannot represent, reached by
      -- relative years, bare years and month names.
      return maybe_time(pick(int, {
        "+" .. int(7975, 9000) .. "y",
        "-" .. int(130, 400) .. "y",
        tostring(int(10000, 99999)),
        pick(int, MONTHS) .. " " .. int(1, 28) .. " " .. int(10000, 20000),
      })),
        "grammar"
    end
    local n = int(1, 3) == 1 and int(32, 2045) or int(1, 31)
    if n >= 111 and n < 1900 then
      return maybe_time(tostring(n)), "TD-128"
    end
    return maybe_time(tostring(n)), "grammar"
  elseif r <= 15 then
    local w = int(1, 53)
    local forms = {
      "w" .. w,
      "w" .. w .. "-" .. int(0, 7),
      int(2020, 2030) .. "-w" .. w,
      int(2020, 2030) .. "-w" .. w .. "-" .. int(0, 7),
    }
    return maybe_time(pick(int, forms)), "grammar"
  elseif r <= 18 then
    local s = time_tok(int)
    if int(1, 3) == 1 then
      s = s .. " " .. pick(int, DAYS)
    end
    return s, "grammar"
  end
  return pick(int, NOISE), "noise"
end

local function stamp(int)
  local y, mo = int(2024, 2028), int(1, 12)
  local d = int(1, 6) == 1 and int(28, 31) or int(1, 28)
  if d > 28 then
    local last = os.date("*t", os.time({ year = y, month = mo + 1, day = 0, hour = 12 })).day
    d = math.min(d, last)
  end
  return string.format("%04d-%02d-%02d %02d:%02d", y, mo, d, int(0, 23), int(0, 59))
end

local function iso_to_time(s)
  local y, mo, d, h, mi = s:match("^(%d+)-(%d+)-(%d+) (%d+):(%d+)$")
  return os.time({ year = y, month = mo, day = d, hour = h, min = mi, sec = 0 })
end

-- TD-123: an answer in organ's grammar that Emacs misreads, decided
-- from its text.
local function misread(answer)
  for tok in answer:gmatch("%S+") do
    if tok:match("^[+-][+-]?%d*%u") then
      return true -- an uppercase unit Emacs compares case-sensitively
    elseif tok:match("^%d+%.%d+$") or tok:match("^%d+%.%d+%.%d%d?$") then
      return true -- a dotted date Emacs's dotted regexp does not take
    elseif tok:match("w%d+%-7$") then
      return true -- ISO weekday 7, past Emacs's -0..-6
    elseif tok:match("^%d%d%d%d%d%d%d%d$") then
      return true -- a compact YYYYMMDD date, which Emacs reads as a year
    end
    local h, mi, dh, dmi = tok:match("^(%d+):(%d%d)%+(%d+):(%d%d)$")
    if h and (h * 60 + mi + dh * 60 + dmi) >= 1440 then
      return true -- a duration past midnight, which Emacs writes as hour 24 or more
    end
    local a, b = tok:match("^(.-)%-%-?(.+)$")
    if a and a:match("%d") and not tok:match("^%d+%-") then
      if not (a:match("^%d%d?:%d%d$") and b:match("^%d%d?:%d%d$")) then
        return true -- a range with an am/pm or `h` part Emacs does not convert
      end
    end
  end
  return false
end

-- TD-127: a range end with a one-digit hour, which organ pads and Emacs
-- writes as typed.
local function padded_end(answer, emacs, got)
  for tok in answer:gmatch("%S+") do
    local e = tok:match("%-%-?(%d:%d%d)$")
    if e then
      return emacs:gsub(" end=" .. e .. "$", " end=0" .. e) == got
    end
  end
  return false
end

local function organ_line(r)
  if not r then
    return "refused"
  end
  return os.date("%Y-%m-%d %H:%M", r.time)
    .. (r.with_time and " T" or " -")
    .. (r.end_hm and (" end=" .. r.end_hm) or "")
end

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
    io.write("conformance date-read: FAIL (emacs not installed, and CI must run the gate)\n")
    os.exit(1)
  end
  io.write("conformance date-read: SKIP (emacs not installed)\n")
  os.exit(0)
end

local problems = {}
for id in pairs(CLASSES) do
  ruled(id, problems)
end

local items = {}
for _, seed in ipairs(SEEDS) do
  local int = new_rng(seed)
  for _ = 1, ITEMS do
    local now, default = stamp(int), stamp(int)
    local k = int(1, 8)
    if k == 1 then
      default = now
    elseif k == 2 then
      default = now:sub(1, 10) .. string.format(" %02d:%02d", int(0, 23), int(0, 59))
    end
    -- Now and then a default before 1900, which mktime cannot represent
    -- on macOS: every answer read against it is refused (TD-128).
    local old_default = int(1, 40) == 1
    if old_default then
      default = string.format("%04d", int(1850, 1899)) .. default:sub(5)
    end
    local a, label = answer(int)
    items[#items + 1] = {
      old_default = old_default,
      seed = seed,
      now = now,
      default = default,
      prefer = pick(int, { "t", "nil", "time" }),
      answer = a,
      label = label,
    }
  end
end

local dir = vim.fn.tempname()
vim.fn.mkdir(dir, "p")
local inf, outf = dir .. "/in.tsv", dir .. "/out.tsv"
local lines = {}
for i, it in ipairs(items) do
  lines[i] = table.concat({ it.now, it.default, it.prefer, it.answer }, "\t")
end
vim.fn.writefile(lines, inf)
local log = vim.fn.system({
  "env",
  "TZ=UTC",
  "LC_ALL=C",
  "timeout",
  "-k",
  "5",
  "600",
  "emacs",
  "--batch",
  "-Q",
  "-l",
  root .. "/tests/conformance/date-read/emacs.el",
  "--eval",
  string.format("(conformance-date-read-run %q %q)", inf, outf),
})
local want = {}
if vim.v.shell_error ~= 0 then
  problems[#problems + 1] =
    string.format("emacs failed (exit %d): %s", vim.v.shell_error, log:sub(1, 2000))
else
  want = vim.fn.readfile(outf)
  if #want ~= #items then
    problems[#problems + 1] = string.format("emacs wrote %d lines for %d items", #want, #items)
  end
end
vim.fn.delete(dir, "rf")

local stats = { items = 0, grammar = 0, refused = 0, classed = 0, disagree = 0 }
local shown = 0
for i, it in ipairs(items) do
  if not want[i] then
    break
  end
  stats.items = stats.items + 1
  local prefer = ({ t = true, ["nil"] = false, time = "time" })[it.prefer]
  local r = date_read.parse(
    it.answer,
    iso_to_time(it.now),
    iso_to_time(it.default),
    { prefer_future = prefer }
  )
  local got = organ_line(r)
  local emacs = want[i]
  -- Emacs's reading with its year clamp off, when the clamp moved it.
  local unforced = emacs:match(" forced=(.*)$")
  emacs = emacs:gsub(" forced=.*$", "")
  local forced = unforced ~= nil
  local uy = unforced and tonumber(unforced:match("^%-?%d+"))
  local ok
  if it.old_default then
    ok = r == nil
    stats.classed = stats.classed + (ok and 1 or 0)
  elseif it.label == "noise" then
    ok = r == nil
    stats.refused = stats.refused + (r == nil and 1 or 0)
  elseif it.label == "grammar" then
    stats.grammar = stats.grammar + 1
    if forced then
      -- TD-126: organ reads the year as Emacs does with its clamp off,
      -- never as clamped; TD-128: a year mktime cannot represent or a
      -- stamp cannot hold is refused.
      if uy < 1900 or uy > 9999 then
        ok = r == nil
      else
        ok = got == unforced
      end
    else
      ok = got == emacs
    end
    if not ok and (misread(it.answer) or padded_end(it.answer, unforced or emacs, got)) then
      ok = r ~= nil
    end
    if ok and got ~= emacs then
      stats.classed = stats.classed + 1
    end
  elseif it.label == "TD-128" then
    ok = r == nil
    stats.classed = stats.classed + (ok and 1 or 0)
  else
    ok = r ~= nil
    if ok and got ~= emacs then
      stats.classed = stats.classed + 1
    end
  end
  if not ok then
    stats.disagree = stats.disagree + 1
    shown = shown + 1
    if shown <= 25 then
      problems[#problems + 1] = string.format(
        "seed %d now %s default %s prefer %s %s %q\n    emacs: %s%s\n    organ: %s",
        it.seed,
        it.now,
        it.default,
        it.prefer,
        it.label,
        it.answer,
        emacs,
        forced and (" (clamp off: " .. unforced .. ")") or "",
        got
      )
    end
  end
end

if stats.disagree > 0 then
  problems[#problems + 1] = string.format("%d unexplained", stats.disagree)
end
local summary = string.format(
  "%d seeds, %d items, %d in organ's grammar, %d noise refused, %d in recorded classes",
  #SEEDS,
  stats.items,
  stats.grammar,
  stats.refused,
  stats.classed
)
if #problems == 0 then
  io.write("conformance date-read ok (" .. summary .. ")\n")
  os.exit(0)
end
io.write(string.format("conformance date-read: FAIL (%d problem(s); %s)\n", #problems, summary))
for _, msg in ipairs(problems) do
  io.write("  " .. msg .. "\n")
end
os.exit(1)
