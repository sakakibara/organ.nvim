# shift gate: items, canonical stamps and classes

The gate generates lines holding timestamps (planning lines, plain stamps,
CLOCK lines) from five fixed seeds and shifts every column of every stamp
through Emacs's `org-timestamp-change` (`emacs.el`, as `org-timestamp-up`
and `-down` call it, with a prefix argument when the item has a count)
and through `organ.timestamp_shift`. It runs under `TZ=UTC` and
`TZ=America/New_York` over dates around both 2026 DST changes, each with
`inline_edit.month_overflow` off and, for month and year columns, on. Run
it with `TZ=UTC LC_ALL=C nvim --headless -l tests/conformance/shift/gate.lua`.

No normalize.lua and no corpus: both sides print `LINE<TAB>COL` (the
cursor's 0-based column after the shift), and Emacs prints `!! MESSAGE`
when it signals.

## Canonical stamps

A stamp is canonical when its brackets are of one kind and its text is
`YYYY-MM-DD`, optionally one space and a weekday of letters, optionally
one space and `H:MM` or `HH:MM`, optionally `-H:MM` or `-HH:MM`, then
zero or more cookies, each one space and `[.+]?+N[hdwmy]` (with an
optional `/N[hdwmy]`) or `-N[hdwmy]` / `--N[hdwmy]`, with at most 16
characters after the start time (or the weekday, or the date). On a
canonical stamp, and on a CLOCK line whose stamps are all canonical,
organ's output must equal Emacs's except in these classes, each an
inventory ID the gate checks in `ids.tsv`:

| Class | When |
|-------|------|
| TD-83 | month or year unit, overflow off, day past the target month's end |
| TD-119 | cookie unit moved past `d` or `y` |
| TD-120 | a stamp on the line has a one-digit end hour |
| TD-121 | organ's result holds a stamp with more than 16 characters after its time, which Emacs's regexp cannot match |
| TD-122 | an end minute moved by a count outside -60..119 |

## Other stamps

On every other stamp (TD-121) organ must keep its invariants: a bracket
toggle changes the two brackets only; any other shift keeps every stamp
of the line with its tail and number of cookies, and leaves the shifted
stamp, and both stamps of a CLOCK line, with a weekday matching the date.

## Skipped items

Under America/New_York an item whose input or either result holds a
wall time in the repeated hour of 2026-11-01 is skipped: Emacs's reading
of such a time depends on its previous call and organ's on libc, so
neither is an oracle there.
