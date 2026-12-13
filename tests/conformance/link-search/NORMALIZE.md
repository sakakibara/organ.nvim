# link-search gate: corpus, facts and classes

The gate generates 120 documents per seed from five fixed seeds.

Three in four documents are Org documents. They hold:

- headings with TODO keywords, priorities, `COMMENT`, statistics cookies
  and tags;
- targets in many contexts;
- `#+NAME:` lines;
- `CUSTOM_ID` drawers in valid and invalid places;
- src and example blocks with `-l` formats and coderefs;
- bracket links.

The rest are plain-text documents with `*` and form-feed outline lines.

Each document gets search strings drawn from its own names, perturbed by
case, spacing, a newline plus indent, cookies, and the `*`, `#`, `(...)`
and `/.../` forms, plus non-matches. Run the gate with
`TZ=UTC LC_ALL=C nvim --headless -l tests/conformance/link-search/gate.lua`.

## Emacs side

`emacs.el` puts each document in a buffer: `org-mode` for Org documents,
`text-mode` for the rest. Every search runs in a fresh buffer.

Each search string is first collapsed as org-element's link parser
collapses a bracket link's path: every `[ \t]*\n[ \t]*` becomes one
space. It then goes to `org-link-search` under each value of
`org-link-search-must-match-exact-headline`:

- `query-to-create`, answered no, and answered yes on a fresh buffer when
  it asks;
- `t`;
- `nil`.

A search for a generated link's text passes the link's start plus 2 as
`avoid-pos`, as `org-link-open` does for a fuzzy link.

`org-occur` and `org-do-occur` are stubbed to record their regexp.

Both sides print JSON lines. Rows, columns and offsets are 0-based
characters; a column is the offset from the line's start, not
`current-column`.

## Facts (G1)

Emacs prints what org-element answers for the questions the search asks
it:

- `T`: `org-element-context` on the second `>` of every `>>`: the target's
  start, or -1.
- `E`: `org-element-at-point` at the end of every non-blank row. The
  fields are whether it is a src or example block, its `:label-fmt`, and
  its `:name`.

organ prints `organ.link_search`'s answers from its grammars. `T` facts
are compared exactly. `E` facts are compared on block-ness, on the format
when a block, and on the name for `#+NAME:` rows, which are the only rows
whose name the search reads.

## Results (G2)

Each result is the type `org-link-search` returned (or `!!` and the
message), the row and column of point, and the buffer after a created
heading. organ must give the same.

An empty coderef search `()` runs in its own Emacs process under a 3 s
timeout, since Emacs may never return.

The gate fails when any step of the search, from 1 to 9, was never
reached.

## Classes

Each class is an inventory ID that `ids.tsv` must rule in a way that
allows the difference.

| Class | When |
|-------|------|
| BL-133 | Search `()`: Emacs hangs (the timeout kills it); organ reports the error `No match for coderef:` with an empty label. |
| BL-134 | A text-mode document: org-element signals `rx '**' range error` (a form-feed outline line). Emacs's search fails, or its fact is that error. organ must then give what Emacs gives on the document's twin with every form feed turned into `*` (the two outline alike, and neither starts an Org heading). |

## Avoided shapes

These are grammar divergences with an open FIX entry. The generator
leaves each shape out while the entry's `index.tsv` row is not `pass`,
and the gate fails once that row is `pass`, so the P1 step that fixes the
grammar must restore the shape.

| ID | Shape |
|----|-------|
| PR-8 | targets in headings, table cells, item tags, verse blocks and `#+CAPTION` (the grammar reads inline objects only in paragraphs) |
| PR-9 | blocks and `#+NAME` inside list items |
| PR-10 | unterminated blocks, and headings inside blocks |
| PR-11 | a block closed by another kind's end line |
| PR-12 | an end line with trailing text |
| PR-21 | `#+NAME` before `#+TBLFM` or `#+CALL` |
| PR-53 | `#+NAME:` aliases (`DATA`, `LABEL`, `RESNAME`, `SOURCE`, `SRCNAME`, `TBLNAME`): the grammar does not read them as affiliated keywords |
| PR-54 | targets with brackets (`<<a[q]>>`), after an extra `<` (`<<<a>>`), or in an inline footnote |

`LINK_SEARCH_NO_AVOID=1` generates the avoided shapes too, for triage;
`LINK_SEARCH_SHOW=N` reports up to N differences.
