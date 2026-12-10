<p align="center">
  <img src="assets/icons/png/organ-512.png" alt="organ.nvim" width="180">
</p>

<h1 align="center">organ.nvim</h1>

<p align="center">
  <strong>Org mode + org‑roam for Neovim.</strong><br>
  Tree‑sitter grammar. SQLite index. Native everything.
</p>

<p align="center">
  <a href="./LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="License: MIT"></a>
  <a href="https://neovim.io/"><img src="https://img.shields.io/badge/Neovim-0.11%2B-57A143.svg?logo=neovim&logoColor=white" alt="Neovim 0.11+"></a>
</p>

<p align="center">
  <a href="#why-organnvim">Why</a> ·
  <a href="#demo">Demo</a> ·
  <a href="#install">Install</a> ·
  <a href="#quickstart">Quickstart</a> ·
  <a href="#features">Features</a> ·
  <a href="#commands">Commands</a> ·
  <a href="#configuration">Config</a> ·
  <a href="#native-os-notifications">Notifications</a> ·
  <a href="#differences-from-emacs">vs Emacs</a> ·
  <a href="./CONTRIBUTING.md">Contribute</a>
</p>

---

## Why organ.nvim

A full `org-mode` + `org-roam` reimplementation in Neovim.  Tree-sitter
grammar, SQLite index, native pickers / completion / icons.  Files
written by Emacs read back unchanged, and files written by organ stay
valid Emacs org as long as you don't opt into organ's grammar
extensions (repeater alarm / repeater filter on timestamps).  No
background daemon, no external indexing process — the SQLite index is
updated in-process via a LuaJIT FFI wrapper around libsqlite3.

Built for users who want the org-roam workflow (id-linked notes,
dailies, backlinks) in Neovim **with Emacs file compatibility on
standard syntax** — not a from-scratch reimagining.

## Demos

Click a row to expand.  All demos are auto-rendered from
[`assets/tapes/`](./assets/tapes/) on every push.

<details open>
<summary><strong>Agenda</strong> — week / day views, log mode, in-place todo cycle</summary>

<p align="center">
  <img src="https://raw.githubusercontent.com/sakakibara/organ.nvim/demos/agenda.gif" alt="agenda demo" width="780">
</p>

</details>

<details>
<summary><strong>Capture</strong> — quick task / note from any context</summary>

<p align="center">
  <img src="https://raw.githubusercontent.com/sakakibara/organ.nvim/demos/capture.gif" alt="capture demo" width="780">
</p>

</details>

<details>
<summary><strong>Refile</strong> — move a subtree to a target outline</summary>

<p align="center">
  <img src="https://raw.githubusercontent.com/sakakibara/organ.nvim/demos/refile.gif" alt="refile demo" width="780">
</p>

</details>

<details>
<summary><strong>Roam</strong> — id-linked notes, dailies, backlinks sidebar</summary>

<p align="center">
  <img src="https://raw.githubusercontent.com/sakakibara/organ.nvim/demos/roam.gif" alt="roam demo" width="780">
</p>

</details>

<details>
<summary><strong>Babel</strong> — execute src blocks, results inline</summary>

<p align="center">
  <img src="https://raw.githubusercontent.com/sakakibara/organ.nvim/demos/babel.gif" alt="babel demo" width="780">
</p>

</details>

<details>
<summary><strong>Cycle</strong> — <code>&lt;S-Tab&gt;</code> SHOW_ALL → OVERVIEW → CONTENTS, <code>&lt;Tab&gt;</code> per-heading</summary>

<p align="center">
  <img src="https://raw.githubusercontent.com/sakakibara/organ.nvim/demos/cycle.gif" alt="cycle demo" width="780">
</p>

</details>

<details>
<summary><strong>Structure</strong> — promote / demote / move subtrees with <code>&lt;M-h/j/k/l&gt;</code></summary>

<p align="center">
  <img src="https://raw.githubusercontent.com/sakakibara/organ.nvim/demos/structure.gif" alt="structure demo" width="780">
</p>

</details>

<details>
<summary><strong>Archive</strong> — Emacs <code>org-archive-location</code> syntax (file + headline + per-buffer / per-subtree overrides)</summary>

<p align="center">
  <img src="https://raw.githubusercontent.com/sakakibara/organ.nvim/demos/archive.gif" alt="archive demo" width="780">
</p>

Configure via `archive.location = "FILE::HEADLINE"`.  `%s` in `FILE` is the source basename (Emacs convention).  Empty `HEADLINE` part = subtree appended at the archive file's top level (Emacs default).  Buffer-level `#+ARCHIVE:` directive and per-subtree `:ARCHIVE:` property both override.  Inherited tags are written as `:ARCHIVE_ITAGS:` (ancestor tags + `#+FILETAGS:`).  Full reference: `:h organ-config-archive`.
</details>

<details>
<summary><strong>Tables</strong> — <code>&lt;Tab&gt;</code> cell navigation + <code>:Org table eval_formulas</code></summary>

<p align="center">
  <img src="https://raw.githubusercontent.com/sakakibara/organ.nvim/demos/table.gif" alt="table demo" width="780">
</p>

</details>

<details>
<summary><strong>Links</strong> — <code>&lt;CR&gt;</code> follow, <code>&lt;C-o&gt;</code> back via vim's jumplist</summary>

<p align="center">
  <img src="https://raw.githubusercontent.com/sakakibara/organ.nvim/demos/link.gif" alt="link demo" width="780">
</p>

</details>

## Install

**Requires** Neovim 0.11+, SQLite 3, and `git` + `make` + a C compiler
to build the tree-sitter grammars.  No Node / npm / pnpm — the grammar
repos (`tree-sitter-organ`, `tree-sitter-organ-inline`) commit the
generated `parser.c`; install clones them and runs `make`.

**Keep `tablature.nvim` up to date.**  organ delegates every table
operation to it and checks first that the installed copy can do what
organ expects.  An older copy rewrites a table wrongly -- a row whose
cells hold `-` turns into a horizontal rule and its contents are gone --
so organ disables the table commands and says so once instead of letting
that reach your file.  If you see that message, update tablature.nvim
through your plugin manager and restart Neovim.  `:checkhealth organ`
reports the same state at any time.

<details open>
<summary><strong>lazy.nvim</strong></summary>

```lua
{
  "sakakibara/organ.nvim",
  dependencies = {
    "sakakibara/tablature.nvim",
    "sakakibara/narrow.nvim",
  },
  build = function() require("organ.grammar_install").install() end,
  config = function()
    require("organ").setup({
      org_dir = vim.fn.expand("~/org"),
    })
  end,
}
```

</details>

<details>
<summary><strong>vim.pack</strong> (Neovim 0.12+, no third‑party manager)</summary>

```lua
vim.pack.add({
  "https://github.com/sakakibara/tablature.nvim",
  "https://github.com/sakakibara/narrow.nvim",
  "https://github.com/sakakibara/organ.nvim",
})
require("organ.grammar_install").install()  -- one-time, idempotent
require("organ").setup({
  org_dir = vim.fn.expand("~/org"),
})
```

</details>

The build step compiles the grammar revisions this version of organ pins
into `<stdpath data>/organ/parser/`.
If a build fails (no compiler yet, say), organ warns once with the log
path.  Opening an org file in a later Neovim session retries the build
in the background; `:Org install_grammars` retries on demand.
nvim‑treesitter is **not** required.

**Related repositories** (your plugin manager fetches the runtime
deps automatically; `grammar_install` clones the grammars on first
run):

- [tablature.nvim](https://github.com/sakakibara/tablature.nvim) — table editing primitives
- [narrow.nvim](https://github.com/sakakibara/narrow.nvim) — subtree narrowing
- [tree-sitter-organ](https://github.com/sakakibara/tree-sitter-organ) — block-level grammar
- [tree-sitter-organ-inline](https://github.com/sakakibara/tree-sitter-organ-inline) — inline grammar (emphasis, links, timestamps, ...)

### Heads-up: foldtext + statuscolumn auto-apply

Organ ships with `fold.auto_foldtext = true` and `fold.auto_statuscolumn = true`
by default.  On org buffers (win-local + ftplugin-scoped), this sets:

- `'foldtext'` to organ's treesitter-coloured heading + ellipsis renderer
- `'statuscolumn'` to a default of `%s` (signs) + line# + fold chevron

Non-org buffers keep your global settings unchanged.  If you already
have a custom `'foldtext'` or `'statuscolumn'` you want on org
buffers too, disable the auto-apply:

```lua
require("organ").setup({
  fold = {
    auto_foldtext = false,
    auto_statuscolumn = false,
  },
})
```

Companion `'fillchars'` for the dotted-line filler vim draws past
foldtext: `auto_foldtext = true` overrides win-local
`fillchars.fold` to space on org buffers (your other fillchars
entries — eob, vert, msgsep — are preserved via merge).  Non-org
buffers keep your global fillchars unchanged.

See the "Foldtext" and "Statuscolumn" sections below for the
helpers you can call from your own wrappers.

## Quickstart

```vim
:Org scan               " index your org_dir into SQLite
:Org agenda             " open the agenda
:Org find               " fuzzy-find headlines
:Org capture            " run a capture template
:Org clock in           " start a clock on the headline at cursor
:Org roam daily today   " open today's daily note
```

All commands are subcommands of a single `:Org` user command. Type
`:Org <Tab>` to see the full list, or `:Org <prefix><Tab>` to filter.

Default global keymaps under `<Leader>o*`:

| Action            | Key            |
|-------------------|----------------|
| Capture           | `<Leader>oc`   |
| Agenda            | `<Leader>oa`   |
| Find              | `<Leader>of`   |
| Find link         | `<Leader>ol`   |
| Roam find/insert  | `<Leader>or`   |
| Daily note        | `<Leader>od`   |
| Daily (pick date) | `<Leader>oj`   |
| Clock in / out    | `<Leader>oi` / `<Leader>oo` |

## Features

| Area | What's in it |
|---|---|
| **Core org** | TODO cycling (multi-sequence + annotated keys + fast-selection), LOGBOOK state changes, dependency guards (`:ORDERED:`, parent-blocked-by-children, checkbox), capture, refile, archive, attach, clocking, properties, tag inheritance, footnotes, columns, habits, holidays, inline tasks |
| **Agenda** | Daily / week / todo-list / tags / search / stuck-projects views, time grid + `← now` marker, log-mode (closed / clock / state), entry-text mode, sticky buffers, repeater expansion, `:ORDERED:` / `#+CATEGORY:` respect, bulk select + action menu, vim-native `u` / `<C-r>` undo, sparse trees |
| **Roam** | Nodes (`:ID:` IDs), dailies, backlinks sidebar (tab-local + persistent resize), node-find / link-insert pickers, graph export (DOT + Mermaid), linkify pass |
| **Tables** | Auto-align, row/col ops, sort, CSV/TSV I/O, native pure-Lua Calc-compatible engine: bignum / rational / IEEE float / units / finance / matrix algebra / symbolic deriv-integ-limit |
| **Babel** | Built-in: sh / bash / zsh / fish / python / lua / ruby / perl / js / ts / php / R / scheme.  `:session` header keeps a REPL alive across blocks.  Add more via `babel.languages.<lang> = ...` |
| **Citations** | Native BibTeX + CSL-JSON parsers, APA / Chicago / IEEE styles, completion source (blink.cmp / nvim-cmp), integrated into every export backend |
| **Export** | 9 native backends: markdown / html / latex / pdf / beamer / ascii / texinfo / opml / ics.  PDF renders via a built-in pure-Lua writer (no LaTeX needed) or an opt-in TeX engine.  Multi-project publish pipeline.  No Emacs or pandoc dependency |
| **Authoring** | Macros, `#+SETUPFILE:` / `#+INCLUDE:` expansion, dynamic blocks, modal SRC-block edit, LaTeX fragment rendering |
| **Modern UX** | Per-level bullet glyphs (◉ ○ ◈ ◇), block frames (`┌── lang ──` / `└──`), TODO/timestamp pills, star concealment, link conceal, all opt-in |
| **OS notifications** | macOS / Linux / Windows desktop notifications that fire **even when Neovim is closed**.  Strictly opt-in.  See [Notifications](#native-os-notifications) |
| **Pickers + UI** | Auto-detects snacks → telescope → fzf-lua → `vim.ui.select` (built-in fallback).  Completion: blink.cmp → nvim-cmp → omnifunc.  Icons: mini.icons → nvim-web-devicons |
| **Quality of life** | Pomodoro / countdown timer, profiler (`:Org profile`), refile picker shows breadcrumb path, which-key group labels, LazyVim-style keymap descriptions |

## Commands

<details>
<summary><strong>Index, scan, watcher</strong></summary>

`:Org scan`, `:Org index`, `:Org status`, `:Org watch start`,
`:Org watch stop`, `:Org watch status`
</details>

<details>
<summary><strong>Agenda</strong></summary>

`:Org agenda` (interactive dispatcher with no args; named view via
`:Org agenda <name>`), `:Org agenda custom`, `:Org agenda day`,
`:Org agenda week`, `:Org agenda todos`, `:Org agenda tags [query]`,
`:Org agenda search [query]`, `:Org stuck_projects`

In‑agenda keymaps (vim‑idiomatic, override avoided where possible):
`<CR>`/`gs`/`gv` jump/split/vsplit, `r` refresh, `q` close, `/` filter,
`u`/`<C-r>` undo/redo bulk delete, `<Tab>` fold, `]]`/`[[` next/prev
block, `t`/`T` TODO cycle/set, `+`/`-`/`=` priority raise/lower/clear,
`s`/`D` schedule/deadline, `gT` set tags, `A` archive row, `gA`
show/hide archived, `gC` clock report, `I`/`O` clock in/out, `R`
refile, `<M-CR>` add new entry, `f`/`b` next/prev period, `.` today,
`gj` jump to date, `gd`/`gw` day/week view, `e` effort filter
(`<30min`, `>=1h`, `1:00..2:00`; values read as Emacs's org-duration
reads them, so `m` is a month), `<Space>` bulk mark, `gM` mark all,
`gB` bulk action menu, `g?` help.
</details>

<details>
<summary><strong>Pomodoro / countdown timer</strong></summary>

`:Org timer start [duration]` (default 25m; accepts `25`, `25m`, `90s`,
`1h`, `1h30m`, `0:25:00`), `:Org timer stop`, `:Org timer pause`
(toggles), `:Org timer status`. Statusline component:
`require("organ.timer").statusline()` returns `"⏲ 18:42"` /
`"⏸ 18:42"` / `""`.
</details>

<details>
<summary><strong>Profile / instrumentation</strong></summary>

`:Org profile start [slow_ms]` wraps the indexer + agenda hot paths,
`:Org profile stop` prints the report, `:Org profile report` shows
running totals without stopping. Surfaces slow calls (≥ 50 ms by
default) with example inputs.
</details>

<details>
<summary><strong>Capture, refile, archive</strong></summary>

`:Org capture` (template via `:Org capture <key>`), `:Org capture_prompt`,
`:Org refile`, `:Org archive subtree`, `:Org archive to_sibling`,
`:Org archive set_tag`, `:Org unarchive`
</details>

<details>
<summary><strong>TODO, planning, clock</strong></summary>

`:Org todo`, `:Org schedule`, `:Org deadline`, `:Org toggle_ordered`,
`:Org set_effort`, `:Org migrate_effort`, `:Org clock in`,
`:Org clock out`, `:Org clock jump`, `:Org clock cancel`,
`:Org clock report`
</details>

<details>
<summary><strong>Find, links, attach</strong></summary>

`:Org find`, `:Org find file`, `:Org find link`, `:Org find ref`,
`:Org find tag`, `:Org find todo`, `:Org goto`, `:Org follow_link`,
`:Org store_link`, `:Org insert_link`, `:Org id get_create`,
`:Org id update`, `:Org backlinks`, `:Org attach [path]`,
`:Org attach open`, `:Org attach reveal`, `:Org attach screenshot`,
`:Org attach url <url>`
</details>

<details>
<summary><strong>Subtree, structure, properties, tags</strong></summary>

`:Org promote`, `:Org demote`, `:Org promote_headline`,
`:Org demote_headline`, `:Org move_up`, `:Org move_down`,
`:Org cut_subtree`, `:Org copy_subtree`, `:Org paste_subtree`,
`:Org narrow_to_subtree`, `:Org widen`, `:Org set_property`,
`:Org delete_property`, `:Org set_tags`, `:Org columns`
</details>

<details>
<summary><strong>Lists, checkboxes, tables, sparse trees, footnotes</strong></summary>

`:Org toggle_checkbox`, `:Org toggle_item`, `:Org list sort`,
`:Org list repair`, `:Org list demote`, `:Org list promote`,
`:Org list to_subtree`, `:Org update_statistics`,
`:Org table sort`, `:Org table_*` (insert/delete/move row/col),
`:Org table eval_formulas`, `:Org table import`, `:Org table export`,
`:Org sparse_tree_*` (`todo` / `tag` / `regex` / `match` / `clear`),
`:Org footnote_*` (`insert` / `jump` / `normalize` / `renumber` / `sort`)
</details>

<details>
<summary><strong>Citations, macros, babel, dynamic blocks</strong></summary>

`:Org cite preview [style]`, `:Org cite bibliography [style]`,
`:Org cite find`, `:Org expand_preview`, `:Org babel execute`,
`:Org babel execute_buffer`, `:Org babel tangle`, `:Org update_dblock`,
`:Org update_all_dblocks`, `:Org edit_special`,
`:Org inline_task_insert`
</details>

<details>
<summary><strong>Export and publish</strong></summary>

`:Org export_*` (`markdown` / `html` / `latex` / `beamer` / `ascii` /
`texinfo` / `opml` / `ics` / `ics_all`), `:Org publish <project>`,
`:Org publish_all`
</details>

<details>
<summary><strong>Roam</strong></summary>

`:Org roam`, `:Org roam insert`, `:Org roam buffer`,
`:Org roam daily today` / `roam_daily_yesterday` / `roam_daily_tomorrow`,
`:Org roam daily [<iso>]`, `:Org roam graph`, `:Org roam graph_mermaid`,
`:Org roam linkify`, `:Org roam linkify_buffer`
</details>

<details>
<summary><strong>LaTeX, images, misc</strong></summary>

`:Org latex_preview`, `:Org latex_render`, `:Org latex_cache_purge`,
`:Org image_reveal`, `:Org toggle_inline_images`, `:Org pretty_entities`,
`:Org conceal toggle`, `:Org complete`, `:Org increment` /
`:Org decrement`, `:Org meta_return`, `:Org set`, `:Org toggle`,
`:Org unset`, `:Org config`, `:Org habits`, `:Org fetch_holidays`,
`:Org protocol`
</details>

## Formatting

Structural normalisation that preserves headlines, list bullets, drawers,
blocks, planning lines, and tables: trailing whitespace, headline spacing,
tag column, drawer values, list indentation, table alignment.

Prose is left as written. Reflowing it is `gq`, the explicit request, which
wraps to `format.wrap.width`, else `textwidth`. To have `:Org format` refill
prose too, set `format = { wrap = { enabled = true } }`.

| Trigger | Effect |
|---------|--------|
| `gq` motion (e.g. `gqip`) | Rewrap that paragraph (Vim's `formatexpr` is wired to organ.format). |
| `:Org format` | Normalise the whole buffer. |
| `:'<,'>Org format` | Normalise the visual selection. |
| LSP `textDocument/formatting` | Same — `vim.lsp.buf.format()` works out of the box. |

Auto‑format‑on‑save is intentionally not bundled. The organ in‑process
LSP server advertises `documentFormattingProvider` +
`documentRangeFormattingProvider`, so any standard formatter‑runner
drives it:

<details>
<summary><strong>built‑in LSP (no extra plugin)</strong></summary>

```lua
vim.api.nvim_create_autocmd("BufWritePre", {
  pattern = "*.org",
  callback = function() vim.lsp.buf.format({ async = false }) end,
})
```

</details>

<details>
<summary><strong>conform.nvim</strong></summary>

```lua
require("conform").setup({
  formatters_by_ft = { org = { lsp_format = "prefer" } },
  format_on_save = { timeout_ms = 800 },
})
```

</details>

<details>
<summary><strong>direct Lua hook (no LSP, no plugin)</strong></summary>

```lua
vim.api.nvim_create_autocmd("BufWritePre", {
  pattern = "*.org",
  callback = function() require("organ.format").format_buffer(0) end,
})
```

</details>

Programmatic API (Lua):

```lua
require("organ.format").format_buffer(0)        -- format current buffer
require("organ.format").format_range(0, 5, 20)  -- format lines 5–20 (1-based, inclusive)
local out = require("organ.format").format_lines(input_lines, 80)  -- pure
```

## Configuration

`require("organ").setup({...})` — five conventions:

1. **List/map collections REPLACE on user override** (e.g.
   `capture.templates`, `agenda.views`).  Compose with defaults
   explicitly via `require("organ.defaults")`.
2. **Keymap blocks deep-merge** — `keymaps.<name> = "<lhs>"`
   overrides; `false` disables; whole-block `keymaps = false`
   disables them all.
3. **`enabled = true`** at every feature root.
   `<feature>.enabled = false` removes the feature entirely
   (keymaps off, autocmds off, `:Org` subcommands removed).
4. **`nil` is "absent"** — to disable, use `false`.
5. **Defaults are public** — `require("organ.defaults")` is the
   canonical tree; copy + compose.

```lua
require("organ").setup({ property = { enabled = false } })
require("organ").setup({
  structure = { keymaps = { promote_subtree = "<Leader>op" } },
})
require("organ").setup({ global_keymaps = { find = false } })
```

Full surface: `:h organ-config`.

## LSP

organ ships an **in-process LSP server**.  Every org buffer gets
a client attached automatically on `FileType=org` -- no
`vim.lsp.start` boilerplate, no lspconfig entry, no Mason
install.  It's a Lua module, not a separate process.

What it exposes:

- `K` -- hover (headline summary, ID resolution, link target preview)
- `gd` -- go to definition (jump to ID target / footnote / link)
- `gr` -- references (every link pointing at the headline at cursor)
- `<F2>` -- rename (rename a headline + update inbound links)
- `documentSymbol` / `workspace/symbol` -- outline + cross-file find
- `foldingRange`, `documentLink`, `codeAction`, `diagnostic`
- `formatting` -- `vim.lsp.buf.format()` runs `:Org format`

Tools that "just work" via LSP: aerial.nvim, symbols-outline.nvim,
telescope-lsp-*, fzf-lua's `lsp_*` pickers, trouble.nvim,
nvim-navic.

Opt out: `require("organ").setup({ lsp = { enabled = false } })`.

## Native OS notifications

Agenda alarms can fire **even when Neovim is closed**, via the OS
scheduler.  **Strictly opt-in** — nothing is installed, registered,
or scheduled until you enable it.

```lua
require("organ").setup({
  alarms = {
    enabled        = true,
    local_schedule = true,    -- route reminders through the OS
    lookahead_hours = 48,
  },
})
```

| Platform | Scheduler | Delivery |
|---|---|---|
| macOS | LaunchAgent + bundled Swift helper | "Organ"-attributed banner |
| Linux | `at(1)` / `systemd-run --user` | `notify-send` |
| Windows | `Register-ScheduledTask` | WinRT toast |

Commands: `:Org notifier install` / `test` / `status` / `doctor` /
`clear` / `uninstall`.  See `:h organ-notifier` for the install
layout, manual-removal recipes, and platform-specific setup.

## Foldtext

Helper for users with a custom `'foldtext'`:

| Helper | Replaces | Why |
|---|---|---|
| `require("organ.fold").foldtext()` | what `'foldtext'` evaluates to | Vim's builtin `foldtext()` returns `+--  N lines: <line>` for any closed fold.  On org buffers that throws away the heading's TODO / title / tag colors and the Emacs-style `…` ellipsis.  The helper returns treesitter-coloured `{text, hl}` segments + ellipsis when the fold hides real content.  Driven by the `fold.foldtext` config (default `"emacs"`, custom function, or `false`/`nil` to defer to vim's builtin). |

By default `fold.auto_foldtext = true` — organ sets win-local
`'foldtext'` on every org buffer to call into
`organ.fold.foldtext()` for you.  No Lua required.  Win-local +
ftplugin-scoped, so non-org buffers keep your global `'foldtext'`.

If you already have a custom `'foldtext'` you want to keep on org
buffers (e.g. a wrapper that already delegates to organ), set the
flag off and wire it yourself:

```lua
require("organ").setup({
  fold = { auto_foldtext = false },
})

function _G.MyFoldtext()
  if vim.bo.filetype == "org" then
    local ok, fold = pcall(require, "organ.fold")
    if ok then return fold.foldtext() end
  end
  return vim.fn.foldtext()
end
vim.opt.foldtext = "v:lua.MyFoldtext()"
```

When you wire it yourself, organ doesn't touch `'fillchars'`
either.  Vim's default `fold` fillchar is `·`, which draws a
dotted line past organ's foldtext.  Drop it to make the row blank
past the heading:

```lua
vim.opt.fillchars:append({ fold = " " })
```

See "Folded heading appearance" in the Folding section for the
`OrgFolded` highlight that pairs with this.

## Statuscolumn

Two helpers for users with a custom `'statuscolumn'`:

| Helper | Replaces | Why |
|---|---|---|
| `require("organ.fold").statuscolumn_marker(lnum)` | the `foldlevel(lnum) > foldlevel(lnum-1)` "is this a fold start" idiom | That idiom misses heading lines whose foldlevel doesn't strictly exceed the previous line's (sibling headings at the same depth).  The helper marks every heading line as a fold-start. |
| `require("organ.fold.contents").statuscolumn_lnum(lnum, relative)` | the value vim feeds into `%l` / `%r` for `'number'` / `'relativenumber'` | Vim counts buffer lines.  Under CONTENTS view body is concealed but its line numbers are still allocated -- a heading 5 buffer rows down with concealed body would render as `5` even though it's visually adjacent.  The helper returns visible-line distance instead. |

Both helpers degrade to vim-equivalent values outside the contexts they care about, so it's safe to wire both unconditionally.

By default `fold.auto_statuscolumn = true` — organ sets win-local
`'statuscolumn'` on every org buffer to a sensible default (`%s`
signs column + line# + fold chevron).  No Lua required.  Win-local
and ftplugin-scoped, so non-org buffers keep your global
`'statuscolumn'`; gitsigns / diagnostic signs keep rendering on org
buffers via the `%s` placeholder.

If you have your own `'statuscolumn'` (with custom signs columns,
relnum logic, etc.) you want on org buffers too, set the flag off
and wire the helpers yourself:

```lua
require("organ").setup({
  fold = { auto_statuscolumn = false },
})
```

```lua
-- ~/.config/nvim/lua/lib/statuscolumn.lua (or wherever yours lives)
local M = {}

local function number_for(lnum, relnum, virtnum)
  if virtnum and virtnum ~= 0 then return "    " end
  local relative = vim.wo.relativenumber and relnum and relnum ~= 0
  local n
  local ok, contents = pcall(require, "organ.fold.contents")
  if ok and contents.statuscolumn_lnum then
    n = contents.statuscolumn_lnum(lnum, relative)
  else
    n = relative and relnum or lnum
  end
  return string.format("%4d", n)
end

local function fold_for(lnum)
  local ok, organ_fold = pcall(require, "organ.fold")
  if ok and organ_fold.statuscolumn_marker then
    return organ_fold.statuscolumn_marker(lnum)
  end
  -- vim-default fallback if organ isn't loaded
  local fillchars = vim.opt.fillchars:get()
  if vim.fn.foldlevel(lnum) == 0 then return " " end
  if vim.fn.foldclosed(lnum) > 0 then
    return "%#FoldColumn#" .. (fillchars.foldclose or ">") .. "%*"
  elseif vim.fn.foldlevel(lnum) > vim.fn.foldlevel(lnum - 1) then
    return "%#FoldColumn#" .. (fillchars.foldopen or "v") .. "%*"
  end
  return " "
end

function M.render()
  return table.concat({
    "%s",  -- signs
    number_for(vim.v.lnum, vim.v.relnum, vim.v.virtnum),
    " ",
    fold_for(vim.v.lnum),
    " ",
  })
end

return M
```

Then `vim.o.statuscolumn = "%!v:lua.require'lib.statuscolumn'.render()"`.

Vim's built-in `%C` also renders fold markers correctly (it has
direct access to `>N` directives), but adds an indicator on every
line inside an open fold and doesn't help with the relnum-under-conceal
problem, so the helpers stay useful even alongside `%C`.

## Folding

Body lines share the parent heading's foldlevel.  Each heading
section is one fold; `za` on body folds the heading.  CONTENTS view
(third `<S-Tab>` state) hides body via `conceal_lines` extmarks,
leaving every heading visible at every depth.  Auto-bumps
`conceallevel` and `concealcursor` while CONTENTS is active and
restores both on exit.

### CONTENTS view: special-treatment summary

When the third `<S-Tab>` state is active,
several treatments apply for the duration of the mode and are
reverted on exit -- nothing is allowed to persist past the cycle:

- Body line ranges get `conceal_lines = ""` extmarks in the
  `organ_fold_contents` namespace.
- Window `conceallevel` auto-bumps to 2 (if lower) and
  `concealcursor` is set to `nvic` so cursor-on-concealed stays
  hidden.  Saved per-window, restored on exit on every window
  showing the buffer.
- A buffer-local `CursorMoved` autocmd redirects the cursor off
  concealed body to the nearest visible line in the direction of
  travel.  Covers j / k / arrows / gj / gk / search / gg / G / ]]
  / [[ / marks / mouse / any custom mapping -- no user keymap is
  touched.  `BufWinEnter` is included so window switches and tmux
  focus also nudge the cursor off body.
- For correct relnum: vim's built-in `'relativenumber'` counts
  buffer lines, so a 5-row gap of concealed body still shows as
  "5".  Use `require("organ.fold.contents").statuscolumn_lnum(lnum,
  relative)` from a custom statuscolumn to get visible-line
  distance.  Outside CONTENTS the helper degrades to vim-equivalent
  values, so it's safe to wire unconditionally.
- `BufWipeout` and `FileType` (off-org) trigger automatic cleanup
  so state never leaks past the buffer / filetype it was meant for.
- Fold keys (`za` / `zc` / `zo` / `zM` / `zR` / `zm` / `zr`) are
  wrapped buffer-local for the duration of CONTENTS.  Per-heading
  keys stay inside CONTENTS; foldlevel-altering keys leave it.
  - `za` on a heading: cycle that heading's individual visibility
    (FOLDED → CHILDREN → SUBTREE).
  - `zc` on a heading: close to FOLDED state.
  - `zo` on a heading: open fully (SUBTREE state).
  - `zM` / `zR` / `zm` / `zr` (anywhere) and `za`/`zc`/`zo` off a
    heading: leave CONTENTS first, then replay the key so vim's
    default OR the user's prior mapping takes over.
  - Buffer-local prior mappings are snapshotted on enter and
    restored verbatim on leave (callback / rhs / flags / desc).
    Global mappings always return once the buffer-local override
    is removed.
  - **Hard limit**: a non-recursive alias (`nnoremap <X> za`)
    bypasses our override when `<X>` is pressed -- vim's mapping
    system gives no way to intercept a `nnoremap`'d play of the
    same key.  Direct `za` and recursive aliases (`nmap <X> za` /
    `vim.keymap.set("n", "<X>", "za", { remap = true })`) hit the
    override.  For bullet-proof coverage on alternate keys, map
    them to the Lua dispatcher instead:

    ```lua
    vim.keymap.set("n", "<F3>", function()
      require("organ.fold.contents").fold_action("za")
    end)
    ```

    `fold_action(key)` is a no-op pass-through outside CONTENTS,
    so the same mapping behaves like vim's `za` whenever you're
    not in CONTENTS.  Custom logic outside the documented keys
    can scope itself with `require("organ.fold.contents").is_active(0)`.
- `statuscolumn_lnum` counts closed folds as a single visible row
  AND skips conceal-extmark rows, so relnum stays correct in both
  OVERVIEW (closed folds) and CONTENTS (concealed body).

### Folded heading appearance

`organ.fold.foldtext()` renders the folded heading line with
treesitter-aware highlight segments — the TODO keyword, title,
tags keep their natural colors instead of collapsing into a single
`Folded` ribbon.  An `…` ellipsis is appended when the fold hides
real content; all-blank body is left bare.

Organ does not set the `'foldtext'` option itself (same pattern as
statuscolumn / statusline — the user wires the option, organ
provides the function).  Wire it through your global foldtext:

```lua
function _G.MyFoldtext()
  if vim.bo.filetype == "org" then
    local ok, fold = pcall(require, "organ.fold")
    if ok then return fold.foldtext() end
  end
  return vim.fn.foldtext()
end
vim.opt.foldtext = "v:lua.MyFoldtext()"
```

`:checkhealth organ` warns + prints this recipe when foldtext is
left at vim's default.

The `fold.foldtext` config setting selects what
`organ.fold.foldtext()` *returns* — `"emacs"` (default) for the
treesitter-coloured heading line + ellipsis, a custom function
for your own format, or `false` / `nil` to defer to vim's builtin
text.  It does NOT change whether organ touches the option (it
doesn't, regardless of this setting).

To make the row blend with the buffer background instead of vim's
grey `Folded` ribbon, organ defines `OrgFolded` with `bg = "NONE"`
and the ftplugin sets window-local `winhighlight = "Folded:OrgFolded"`
on org buffers.  Override:

```lua
vim.api.nvim_set_hl(0, "OrgFolded", { bg = "#333333" })  -- give it a tint
```

`winhighlight` is window-local and additive — organ skips its
remap if the user already has a `Folded:` entry there, so an
explicit user setting wins.

## Conceal

Per-element switches under `emphasis`.  Each element can be turned
off independently so users can keep `*bold*` markers visible while
still concealing link brackets, etc.

```lua
require("organ").setup({
  emphasis = {
    enabled = true,           -- bumps conceallevel = 2 on attach
    bold     = true,
    italic   = true,
    underline = true,
    strike   = true,
    verbatim = true,
    code     = true,
    links    = true,          -- [[target][description]] -> description
  },
})
```

Runtime: `:Org conceal toggle` toggles all conceal at once;
`:Org conceal toggle <element>` flips one element and re-applies
marks across loaded org buffers.

## Compatibility

organ supports Neovim 0.11 and newer.  CI tests the oldest supported
release (0.11.0), the current stable release, and nightly; nightly is
tested but not supported.

organ has no releases: `main` is the contract.  Commit subjects follow
[Conventional Commits](https://www.conventionalcommits.org/), and a
change that breaks a documented command, option, default, or file
format is marked with `!` (for example `fix(capture)!:`); its commit
message says how to migrate.

## Differences from Emacs

The agenda render mirrors Emacs's defaults (category prefix, `[#A]`
cookies, `Sunday 3 May 2026` headers).  A handful of workflows
intentionally differ — vim-native bindings, structured multi-criteria
filters.  Full list: `:h organ-differences`.

## Contributing

Bug reports, feature requests, and PRs welcome.  See
[`CONTRIBUTING.md`](./CONTRIBUTING.md).

```sh
make test            # bootstrap + build grammar + run suite
make test-only       # tests only (fast iteration)
make lint            # stylua --check
make demos           # rebuild local preview GIFs (preview only)
make help            # all targets
```

Demos in [`assets/tapes/`](./assets/tapes/) are
[VHS](https://github.com/charmbracelet/vhs) `.tape` scripts.  Tapes are
the source of truth; the GIFs are CI-only artifacts, rendered by the
demos workflow onto the `demos` branch after each change to `main`.
Edit a tape, merge, CI re-renders.  See `make help` for `demos-force` /
`demo-deps`.
