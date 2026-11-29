# Ride Knox Ridership Analysis: the handover

This repository is Ride Knox's whole analytical system in one place. A stranger
can clone it, drop in the raw vendor files, run **one command**, and get
everything back: the deliveries triaged, the warehouse rebuilt from nothing,
every raw row accounted for, the annual report built, and the public page ready.

- **Public site:** <https://charlesmunga21.github.io/ride-knox-analysis/>
- **Annual report:** [`annual_report.html`](https://charlesmunga21.github.io/ride-knox-analysis/annual_report.html)(built by the system, served by Pages)
- **Architecture:** [`docs/architecture.png`](docs/architecture.png), every stage, tool and handoff
- **Why each tool:** [`TOOL-DEFENSE.md`](TOOL-DEFENSE.md)

![Architecture](docs/architecture.png)

## Rebuild everything

### 1. Prerequisites

| Tool | Tested version | Notes |
| --- | --- | --- |
| bash | Git Bash 5.3 (Windows) | any bash 4+; every script uses `#!/usr/bin/env bash` |
| Python | 3.10 | `pip install -r requirements.txt` (pandas, openpyxl, matplotlib) |
| sqlite3 (command line) | 3.53 | must be on `PATH` |
| R | 4.5.1 | packages `tidyverse`, `broom` (install once from the R console) |
| Quarto | 1.9 | ships with RStudio; on Windows add `C:/Program Files/RStudio/resources/app/bin/quarto/bin` to `PATH` |

`build_all.sh` checks every one of these first and stops with a clear message
if anything is missing.

### 2. The raw files

Put these ten files in one folder (default `data/` in the repo root; any folder
works through `DATA_DIR`). Request them from the Ride Knox data team.

```
trips_2025.csv            trips_2026_h1.csv         trips_2026_07.csv
trips_2026_08.csv         trips_2026_09.csv         trips_2026_09_resend.csv
trips_2026_10.csv         stations.xlsx             stations_2026.xlsx
weather_knoxville_daily.csv
```

Raw files are **never modified and never committed**: the build only reads
copies, and `.gitignore` keeps them, the database, every working folder and
every secret out of Git.

### 3. The one command

```bash
./build_all.sh                         # raw files in ./data
DATA_DIR=~/Downloads ./build_all.sh    # raw files anywhere else
```

About two and a half minutes later the build prints a summary (also saved to
`out/build_summary.txt`). After a build that changed the report, commit
`annual_report.html` and `annual_report_figs/` so the public page shows the
new version.

**Configuration** (environment variables, all optional): `DATA_DIR` (default
`data`), `RIDE_KNOX_DB` (default `ride_knox_wh.db`), `PYTHON` (default: the
first of `python3`/`python` that has pandas), and the gate thresholds
`RIDE_KNOX_MIN_ROWS` (15000), `RIDE_KNOX_MAX_MALFORMED` (100) and
`RIDE_KNOX_MAX_DUPES` (1000).

## What runs, in order

| Stage | Tool | Code | Reads | Writes |
| --- | --- | --- | --- | --- |
| 0 preflight + reset | Bash | `build_all.sh` | `DATA_DIR` | removes every old build product |
| 1 deliver | Bash | `build_all.sh` | the 7 raw trip files | copies in `incoming/` |
| 2 gate + policy | Bash | `pipeline/intake_gate.sh`, `pipeline/release_quarantine.sh` | `incoming/` | `accepted/`, `quarantine/`, `out/gate_receipts.csv` |
| 3 repair | Bash | `pipeline/prepare_accepted.sh` | `accepted/` | `staging/`, `out/prepare_receipts.csv` |
| 4 load | Python + SQL | `pipeline/load_warehouse.py` running `sql/schema.sql` and `sql/load.sql` | `staging/`, stations, weather, receipts | `ride_knox_wh.db`, `out/system_reconciliation.csv` |
| 5 reporting layer | SQL | `pipeline/report_layer.sh` running `sql/views.sql` and `sql/extracts.sql` | `ride_knox_wh.db` | six extracts in `out/` |
| 6 report | R + Quarto | `report/annual_report.qmd` | `out/` and nothing else | `report/annual_report.html`, `report/figs/` |
| 7 publish | Bash | `build_all.sh` | the built report | `annual_report.html`, `annual_report_figs/` |
| 8 summary | Bash | `build_all.sh` | every receipt | `out/build_summary.txt`, `logs/build_<time>.log` |

Each tool owns one job: Bash triages, moves, counts and orchestrates; Python is
the only code that writes to the database; SQL holds every rule, trip
definition and aggregate; R holds the analysis and figures; Git carries it all;
Pages publishes.

## Where the receipts live

| Question | File |
| --- | --- |
| What did the gate decide about each delivery, and was anything released? | `out/gate_receipts.csv` |
| Which rows did the August repair change? | `out/prepare_receipts.csv` |
| What happened to every raw row of every source file? | `out/system_reconciliation.csv` (also printed in the report) |
| What did the last build do, and how long did each stage take? | `out/build_summary.txt`, `logs/build_<time>.log` |
| Why was a particular row refused? | the `intake` table in `ride_knox_wh.db` keeps every raw row with its outcome |

## The numbers a correct build produces

| Check | Value |
| --- | --- |
| Gate | 5 accepted; `trips_2026_09.csv` quarantined (header mismatch); `trips_2026_10.csv` quarantined (too few rows), then released by policy |
| Ledger | 515,536 raw rows = 484,397 loaded + 31,139 named exclusions; every file closes to the row |
| Warehouse | 483,702 trips (2025: 248,990; 2026: 234,712) |
| Reportable trips | 481,770 |

The 2026 warehouse holds 396 fewer trips than the course's `rides_2026.csv`
(235,108) on purpose: this warehouse refuses the impossible at the door (356
trips that end at or before they start, 40 with no start time), where the
starter pack stores them and filters them later. Both reach the same
481,770 reportable trips. The reasoning is in `TOOL-DEFENSE.md`.

## Safe to re-run

**Yes.** Stage 0 deletes every build product (working folders, `out/`, the
database, the last report) before anything else runs, so nothing from an
earlier run can leak in or be counted twice. The same raw files always produce
the same gate verdicts, ledger, warehouse and extracts. The only thing that
changes between two builds is the report's date line.

## Fails if

- a tool is missing from `PATH` (bash, Python with pandas + openpyxl, sqlite3,
  Rscript, quarto), or any of the ten raw files is missing from `DATA_DIR`;
- a staged file's row count differs from what pandas reads (a row would vanish
  without a name);
- any source file's ledger does not close, or `migrate_trips` inserts a
  different number of trips than the rules predicted (the load rolls back);
- two weather rows share a date but disagree;
- any SQL statement errors, or an extract comes out empty;
- the report cannot find `out/` (deliberately: no extracts, no report).

A quarantine is **not** a failure. A delivery the gate refuses is recorded in
the receipts and counted in the ledger as held at the gate, and the build
carries on with what was accepted.

## Repository layout

```
build_all.sh               the one command
pipeline/                  intake_gate.sh, release_quarantine.sh, prepare_accepted.sh,
                           load_warehouse.py, report_layer.sh
                           (+ the Week 10 briefing scripts, see below)
sql/                       schema.sql, load.sql (the intake rules), views.sql,
                           extracts.sql (+ reconciliation.sql, reports.sql, indexes.sql)
report/annual_report.qmd   the annual report source
annual_report.html         the published report (the one committed generated file)
annual_report_figs/        the two figures the front page shows
index.md, _config.yml      the GitHub Pages site
docs/                      architecture diagram and the script that draws it
TOOL-DEFENSE.md            why each tool
REFLECTION.md              reflection and AI disclosure
2025/, 2026/               the earlier chapters (notebooks and memos)
```

## Earlier chapters

- [`2025/memo.md`](2025/memo.md): what caused the 2025 decline (the July 2025
  price increase). Notebook: `2025/analysis.ipynb`.
- [`2026/memo_2026.md`](2026/memo_2026.md): the six-month Day Pass verdict.
  Notebook: `2026/analysis_2026.ipynb`.
- [`DATA-DICTIONARY.md`](DATA-DICTIONARY.md): the raw file columns.
- `project.ipynb`: the SQL module notebook that first ran `sql/schema.sql` and
  `sql/load.sql` interactively. `pipeline/load_warehouse.py` now runs the same
  statements unattended.
- `pipeline/run_briefing.sh` and `pipeline/check_data.sh`: the Week 10 Monday
  briefing. They are not part of `build_all.sh`; they need `RIDE_KNOX_API_KEY`
  (see `.env.example`), and `run_briefing.sh` commits its own summary file.
