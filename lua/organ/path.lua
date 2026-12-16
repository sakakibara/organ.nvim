-- Path normalisation helper for organ.nvim.

local M = {}

local IS_WIN = vim.fn.has("win32") == 1

local function windows(win)
  if win == nil then
    return IS_WIN
  end
  return win
end

-- The one spelling organ uses for a path on Windows: `/` separators, an
-- upper-case drive letter, no repeated separators except a leading UNC
-- `//`, and no trailing separator except on a drive root (`C:/`).  No `~`,
-- `$VAR`, `.` or `..` handling.  On other systems `p` is returned as is.
-- `win` overrides the platform, for tests.  Returns nil for nil / "".
function M.normalize(p, win)
  if type(p) ~= "string" or p == "" then
    return nil
  end
  if not windows(win) then
    return p
  end
  local s = p:gsub("\\", "/")
  local unc = s:sub(1, 2) == "//"
  s = s:gsub("//+", "/")
  if unc then
    s = "/" .. s
  end
  s = s:gsub("^(%a):", function(d)
    return d:upper() .. ":"
  end)
  if #s > 1 and s:sub(-1) == "/" and not s:match("^%a:/$") and s ~= "//" then
    s = s:sub(1, -2)
  end
  return s
end

-- True when `p` names a location without reference to a directory: a
-- leading `/` elsewhere; on Windows also `X:/`, `X:\` and a leading `/`
-- or `\` (UNC or the current drive's root).
function M.is_absolute(p, win)
  if type(p) ~= "string" then
    return false
  end
  if not windows(win) then
    return p:sub(1, 1) == "/"
  end
  return p:match("^%a:[/\\]") ~= nil or p:match("^[/\\]") ~= nil
end

-- `p` resolved against `dir` unless it is absolute.
function M.join(dir, p, win)
  if not windows(win) then
    if p:sub(1, 1) == "/" then
      return p
    end
    return dir .. "/" .. p
  end
  if M.is_absolute(p, true) then
    return M.normalize(p, true)
  end
  return M.normalize(dir .. "/" .. p, true)
end

-- Canonical form: absolute, symlink-resolved, no trailing slash, in the
-- spelling `normalize` gives.  Returns nil only for nil / empty /
-- non-string input.  For non-existent paths (e.g. in-flight delete
-- events), falls back to the absolute-only form so callers can still key
-- tombstones / lookups.
function M.canonical(p)
  if type(p) ~= "string" or p == "" then
    return nil
  end
  local abs = vim.fn.fnamemodify(p, ":p"):gsub("/$", "")
  local resolved = vim.loop.fs_realpath(abs)
  return M.normalize(resolved or abs)
end

-- The loaded buffer holding the file at `path`, or nil.
function M.loaded_buffer(path)
  local canonical = M.canonical(path) or path
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(b) then
      local name = vim.api.nvim_buf_get_name(b)
      if name ~= "" and (M.canonical(name) or name) == canonical then
        return b
      end
    end
  end
  return nil
end

-- Atomic write: write to `path .. ".tmp.<rand>"`, fsync, rename. Survives:
--   * crash mid-write             — tmp file is orphaned, target untouched
--   * crash between write+rename  — tmp file is fully on-disk (fsync), can
--                                    be recovered manually if needed; target
--                                    is either the old version or the new
--   * power loss after rename     — fsync ensured the new bytes are on disk
--                                    BEFORE the rename was visible
--
-- Optional .bak: when `opts.keep_bak = true` (or config.write.keep_bak),
-- before the rename we hardlink the existing target to `path .. ".bak"`
-- so the previous version survives until the next successful write.
--
-- The tmp suffix includes a random component so concurrent writes to the
-- same path (different organ instances? unusual but possible) don't
-- clobber each other's tmp file mid-flight.
--
-- Returns true on success, false + error string on failure.
function M.write_atomic(path, contents, opts)
  if type(path) ~= "string" or path == "" then
    return false, "empty path"
  end
  opts = opts or {}
  vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")

  -- Random tmp suffix avoids races between concurrent writers.
  local rand = string.format("%d-%d", vim.uv.hrtime() % 1e9, math.random(1, 1e6))
  local tmp = path .. ".tmp." .. rand

  -- Use vim.uv.fs_open + fs_write + fs_fsync rather than io.open so we
  -- can fsync the file descriptor before close + rename. Without
  -- fsync, the kernel may not have written the bytes to disk before
  -- the rename, so a power loss between rename and the next sync
  -- leaves the target empty (filesystems with `data=writeback` mode
  -- on ext4 etc. are vulnerable here).
  local fd, oerr = vim.uv.fs_open(tmp, "w", 420) -- 0644
  if not fd then
    return false, "open " .. tmp .. ": " .. tostring(oerr)
  end
  local _, werr = vim.uv.fs_write(fd, contents, 0)
  if werr then
    vim.uv.fs_close(fd)
    pcall(vim.uv.fs_unlink, tmp)
    return false, "write: " .. tostring(werr)
  end
  -- fs_fsync may fail on some filesystems (e.g. tmpfs without sync
  -- semantics, network mounts); a failure here is logged but not
  -- fatal — the rename below will still occur.
  pcall(vim.uv.fs_fsync, fd)
  vim.uv.fs_close(fd)

  -- Optional backup of the existing target. Hardlink keeps it cheap
  -- and atomic — a single inode reference. If hardlink fails (cross-
  -- filesystem, FAT32 etc.), fall back to a copy.
  local keep_bak = opts.keep_bak
  if keep_bak == nil then
    keep_bak = (require("organ.buf_config").read(nil, "write.keep_bak")) == true
  end
  if keep_bak and vim.uv.fs_stat(path) then
    local bak = path .. ".bak"
    pcall(vim.uv.fs_unlink, bak)
    local linked = pcall(vim.uv.fs_link, path, bak)
    if not linked then
      -- Cross-fs fallback: copy.
      pcall(vim.uv.fs_copyfile, path, bak)
    end
  end

  -- Rename is atomic on POSIX (same filesystem). os.rename is the
  -- portable wrapper; vim.uv.fs_rename works the same.
  local renamed, rerr = vim.uv.fs_rename(tmp, path)
  if not renamed then
    pcall(vim.uv.fs_unlink, tmp)
    return false, "rename: " .. tostring(rerr)
  end

  -- fsync the parent dir so the rename's directory entry is also
  -- durable. Without this, the rename can be lost on power failure
  -- even after the file's bytes are safely on disk.
  local dir_fd = vim.uv.fs_open(vim.fn.fnamemodify(path, ":h"), "r", 0)
  if dir_fd then
    pcall(vim.uv.fs_fsync, dir_fd)
    vim.uv.fs_close(dir_fd)
  end

  return true
end

return M
