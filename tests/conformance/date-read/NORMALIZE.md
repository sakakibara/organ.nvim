# date-read gate: items, labels and classes

The gate generates date-prompt answers from five fixed seeds, each with a
random now, a default time (equal to now, on now's day, or elsewhere) and
an `org-read-date-prefer-future` value (`t`, `nil`, `time`), and reads
each through Emacs's `org-read-date` (`emacs.el`, now pinned through
`_clock.el`, the default passed as DEFAULT-TIME) and through
`organ.date_read.parse`. Run it with
`TZ=UTC LC_ALL=C nvim --headless -l tests/conformance/date-read/gate.lua`.

No normalize.lua and no corpus: both sides print
`YYYY-MM-DD HH:MM T|-[ end=HH:MM]`, `T` when the answer gave a time.
When Emacs moved the year into 1970..2037 it appends a space, `forced=`
and the answer read again with `org-read-date-force-compatible-dates`
nil.

## Labels

Each answer is generated with a label:

| Label | Answers | Must |
|-------|---------|------|
| grammar | forms organ accepts: empty and `.`, relative specs (signs, counts, units, weekday names, with a time), ISO, compact, slash and dotted dates, month names with a day, a year or both in either order, bare days and years, ISO weeks, clock times and ranges, a time with a weekday | equal Emacs, except in the classes below |
| TD-123 | grammar forms Emacs misreads, generated on purpose (uppercase units, dotted dates without the trailing dot or with a two-digit year) | be read (not refused) |
| TD-128 | dates before 1900 (ISO, slash, dotted, after a month name, a bare year from 111) | be refused |
| noise | answers outside organ's grammar (`tomorrow`, `1 hour`, `10:00 +1d`) | be refused (TD-91) |

A grammar answer Emacs reads, without its clamp, as a year before 1900 or
after 9999 must be refused too (TD-128); the grammar forms include
relative years and bare and month-name years that reach both.

## Classes

A grammar answer may differ from Emacs only when:

| Class | When |
|-------|------|
| TD-126 | Emacs clamped the year, and organ's line equals Emacs's reading with the clamp off |
| TD-127 | the answer's range end has a one-digit hour, which organ pads and Emacs writes as typed |
| TD-123 | the answer holds an uppercase unit, a dotted date Emacs's dotted regexp does not take, ISO weekday 7, a compact `YYYYMMDD` date (Emacs reads it as a year), a time range with an am/pm or `h` part, or a duration that ends past midnight |

The gate checks each class's ID in `ids.tsv` before accepting it.
