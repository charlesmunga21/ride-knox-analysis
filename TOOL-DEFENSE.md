# Tool-selection defense

*Why each stage of this system uses the tool it uses, written for the analyst
who inherits it and will want to change things.*

## Stage by stage

**Intake gate: Bash.** The gate has to judge a file before any parser has an
opinion about it. pandas fails both of this year's hard cases in opposite
directions: it refuses the whole August delivery because 45 rows have nine
fields, and it accepts the September original without complaint because it
matches columns by name, so swapped `rider_type` and `bike_type` columns look
fine. `head`, `awk` and `sort -u` read the file as text and catch both: a header
that breaks the contract and a field count that is wrong. Bash also moves files
between `accepted/` and `quarantine/` in one `mv`, which is what a verdict is.
The October release lives in a separate script so the override is as visible
in the receipts as the verdict it overrules.

**Repair: Bash (`sed`).** See the deliberate "worse tool" below.

**Load: Python, running SQL.** Python is the only code that writes to the
warehouse because it reads Excel (the station directories), lands a CSV in a
staging table untouched (`read_csv(dtype=str)`), and can stop the build when
the arithmetic is wrong. But Python holds none of the rules. Every intake rule
lives in `sql/load.sql` as a named statement, in order, the same file the SQL
module notebook ran. SQL is the right home for them: a rule like "a trip_id
already in `trips` was delivered before" is one `UPDATE … WHERE trip_id IN
(SELECT …)`, every row keeps its outcome in the `intake` table, and the plain
`INSERT` (no `OR IGNORE`) fails the whole statement if a rule missed
something, instead of silently dropping it.

**Reporting layer: SQL.** One view, `report_trips`, defines a reportable trip
once; every count in the report descends from it. The non-member definition is
a column in a lookup table (`rider_types.segment`), not a `CASE` copied into
each query, so the day the next product launches, one `INSERT` changes every
number consistently. Capacity denominators come from `docks_by_year`, which
reads the dock history on 1 July of each year, so 2025 is never divided by 2026's
docks.

**Report: R and Quarto.** `lm()` with `broom` gives the estimate and its interval
in two lines, `ggplot2` gives a figure that meets the Module 12 standard, and
Quarto puts every number in the prose through inline code, so the memo cannot
drift from the analysis. R reads only `out/`, never the database: if the
extracts are gone, the report cannot build, which proves its numbers came
through the pipeline.

**Orchestration: Bash.** `set -euo pipefail` gives "stop everything after the
first failure" for free, and the exit trap names the stage that broke.

## The deliberate "worse" tool: `sed` for the August repair

A CSV parser would be the better tool for fixing a CSV: it understands
quoting, it would not care where a comma falls, and it would generalize to the
next defect. I chose a one-line `sed` instead, because the parser cannot be
the tool that repairs a file it refuses to read. pandas stops at line 282 of
August; the repair has to happen on the raw text, before parsing.

What the better tool would have bought: robustness. My `sed` fixes exactly one
string, `,Market Square, Downtown,`, and nothing else; a different station name
with a comma would get through to the loader. I contain that cost three ways:
the pattern is anchored on the surrounding commas so it cannot touch anything
else; the repair counts the rows it changed into `prepare_receipts.csv`; and
the stage dies if a staged file's row count differs from its source. A new
defect would therefore stop the build loudly at the next stage (pandas would
refuse the file again) instead of slipping through.

## What a handoff cost me

The handoff from Bash to SQL nearly failed silently. `sqlite3` on Windows
(3.53) skips its input entirely when `-cmd` is combined with redirected
`stdin`, and still exits 0. My first `report_layer.sh` "succeeded" and wrote
no extracts. I found it only because the stage checks that every extract exists
and has rows. The fix passes the pragma and the file as separate arguments
(`"PRAGMA foreign_keys = ON;" ".read sql/extracts.sql"`), which I verified
still stops with exit 1 on a SQL error. The lesson I kept: a stage must check
its own output rather than trust a zero exit code.

A second cost is accepted rather than fixed: my schema refuses trips that
end before they start or have no start time, where the starter pack stores
them and filters them later, so my 2026 count is 396 below the course's
anchor. The ledger names every one of those rows, and both designs agree on
the number that matters: 481,770 reportable trips.

## The one generated file in Git

Pages serves committed files and the report is a generated file, so
`annual_report.html` and the two figures in `annual_report_figs/` are committed
on purpose. The cost: the public copy goes stale if someone rebuilds and forgets
to commit. I contain it by having stage 7 replace the release as a whole, so a
removed figure cannot linger, and by keeping every other build product ignored.
The front page types no numbers: the verdict number lives in the generated
figure, so the page cannot disagree with the data.

## What a sixth tool would change

The kit has no way to run the system without me. A CI runner such as GitHub
Actions would run `build_all.sh` on every pull request against a stored copy
of the raw files, so the clean-clone test would happen on every change instead
of when someone remembers. It would also remove the generated-file exception:
the runner could build the report and publish it to Pages directly, and
`annual_report.html` would never need to sit in the repository.
