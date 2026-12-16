-- Active-clock state persistence to <stdpath data>/organ/clock.json.

local M = {}

local function path()
  return vim.fn.stdpath("data") .. "/organ/clock.json"
end

function M.load()
  local p = path()
  if not vim.loop.fs_stat(p) then
    return nil
  end
  local f = io.open(p, "r")
  if not f then
    return nil
  end
  local raw = f:read("*a")
  f:close()
  if not raw or raw == "" or raw == "null" then
    return nil
  end
  local ok, data = pcall(vim.fn.json_decode, raw)
  if not ok or type(data) ~= "table" then
    return nil
  end
  if type(data.active) == "table" then
    data = data.active
  end
  return data
end

function M.save(state)
  local p = path()
  local ok, err =
    require("organ.path").write_atomic(p, vim.fn.json_encode(state), { keep_bak = false })
  if not ok then
    error("clock.state: " .. tostring(err))
  end
end

function M.clear()
  pcall(os.remove, path())
end

return M
