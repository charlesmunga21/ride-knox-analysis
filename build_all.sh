#!/usr/bin/env bash
set -euo pipefail
# build_all.sh -- the one command. From a clean clone plus the raw files,
# rebuild everything: triage the deliveries, rebuild the warehouse from
# nothing, write the extracts, render the annual report, stage the page.
#
#   stage 0  preflight + reset   tools on PATH, raw files present, old build
#                                products removed
#   stage 1  deliver             COPIES of the raw trip files into incoming/
#                                (raw files are never modified)
#   stage 2  gate + policy       intake_gate.sh, then the October release
#   stage 3  repair              prepare_accepted.sh (August sed) -> staging/
#   stage 4  load                load_warehouse.py: sql/schema.sql +
#                                sql/load.sql rules, weather, ledger
#   stage 5  reporting layer     report_layer.sh: views + out/*.csv extracts
#   stage 6  render              quarto renders report/annual_report.qmd,
#                                which reads out/ and nothing else
#   stage 7  publish             copy the rendered report and its two figures
#                                to the repo root (annual_report.html and
#                                annual_report_figs/): the one committed,
#                                generated release that GitHub Pages serves
#   stage 8  summary             out/build_summary.txt
#
# Any failing stage stops every stage after it (set -e), and the exit trap
# names the stage that failed. A gate quarantine is NOT a failure: it is a
# data fact recorded in the receipts.
#
# Configuration (environment, with defaults):
#   DATA_DIR=data              folder holding the raw files (see README)
#   RIDE_KNOX_DB=ride_knox_wh.db
#   PYTHON=<auto>              first of python3 / python that has pandas
#   RIDE_KNOX_MIN_ROWS, RIDE_KNOX_MAX_MALFORMED, RIDE_KNOX_MAX_DUPES
#                              gate thresholds (see pipeline/intake_gate.sh)
#
# Usage: ./build_all.sh          e.g.  DATA_DIR=~/Downloads ./build_all.sh

cd "$(dirname "$0")"
DATA_DIR="${DATA_DIR:-data}"
DB="${RIDE_KNOX_DB:-ride_knox_wh.db}"
export RIDE_KNOX_DB="$DB"

TRIP_FILES="trips_2025.csv trips_2026_h1.csv trips_2026_07.csv trips_2026_08.csv
            trips_2026_09.csv trips_2026_09_resend.csv trips_2026_10.csv"
REFERENCE_FILES="stations.xlsx stations_2026.xlsx weather_knoxville_daily.csv"
REPORT_QMD="report/annual_report.qmd"
REPORT_HTML="report/annual_report.html"
RELEASE_HTML="annual_report.html"
RELEASE_FIGS="annual_report_figs"
FIGURES="integration_verdict.png two_year_monthly.png"

# ---- intake policy, as code ------------------------------------------------
# Files the gate quarantines that this build deliberately releases, with the
# reason recorded in out/gate_receipts.csv. Every other quarantined file
# stays out and is counted in the ledger as held at the gate.
RELEASE_FILE="trips_2026_10.csv"
RELEASE_REASON="October reported as partial; model window ends 2026-09-30"

stamp() { date +%Y-%m-%dT%H:%M:%S; }
say()   { echo "[$(stamp)] build_all: $*"; }
fail()  { echo "[$(stamp)] build_all: ERROR $*" >&2; exit 1; }

mkdir -p logs
LOG="logs/build_$(date +%Y%m%d_%H%M%S).log"
exec > >(tee -a "$LOG") 2>&1

STAGE="0 preflight"
STAGE_TIMES=""
BUILD_START=$SECONDS
trap 'rc=$?; [ $rc -eq 0 ] || [ $rc -eq 3 ] || echo "[$(stamp)] build_all: FAILED in stage $STAGE (exit $rc); later stages did not run. Log: $LOG" >&2' EXIT

begin() { STAGE="$1"; STAGE_T0=$SECONDS; say "---- stage $STAGE ----"; }
end()   { STAGE_TIMES="${STAGE_TIMES}  stage $STAGE: $((SECONDS - STAGE_T0))s"$'\n'; }

# ---- stage 0: preflight + reset ----------------------------------------------
begin "0 preflight"
if [ -z "${PYTHON:-}" ]; then
    for P in python3 python; do
        if command -v "$P" >/dev/null && "$P" -c "import pandas, openpyxl" 2>/dev/null; then PYTHON="$P"; break; fi
    done
fi
[ -n "${PYTHON:-}" ] || fail "no python with pandas + openpyxl on PATH (pip install -r requirements.txt)"
for T in sqlite3 Rscript quarto; do
    command -v "$T" >/dev/null || fail "$T not on PATH (see README prerequisites)"
done
[ -d "$DATA_DIR" ] || fail "DATA_DIR=$DATA_DIR not found; put the raw files there or set DATA_DIR"
MISSING=""
for F in $TRIP_FILES $REFERENCE_FILES; do
    [ -f "$DATA_DIR/$F" ] || MISSING="$MISSING $F"
done
[ -z "$MISSING" ] || fail "raw files missing from $DATA_DIR:$MISSING"
say "tools: $PYTHON, sqlite3 $(sqlite3 --version | cut -d' ' -f1), R $(Rscript -e 'cat(as.character(getRversion()))' 2>/dev/null), quarto $(quarto --version)"
say "inputs: 7 trip files + 3 reference files found in $DATA_DIR"

# every build product goes; nothing from a previous run may leak into this one
rm -rf incoming accepted quarantine staging out "$DB" "$REPORT_HTML" report/annual_report_files report/figs
mkdir -p incoming out
say "reset: removed incoming/ accepted/ quarantine/ staging/ out/ $DB and the last render"
end

# ---- stage 1: deliver copies -------------------------------------------------
begin "1 deliver"
for F in $TRIP_FILES; do cp "$DATA_DIR/$F" incoming/; done
say "copied $(ls incoming/*.csv | wc -l | tr -d ' ') trip files into incoming/ (raw files untouched)"
end

# ---- stage 2: gate + policy ----------------------------------------------------
begin "2 gate"
./pipeline/intake_gate.sh incoming
./pipeline/release_quarantine.sh "$RELEASE_FILE" "$RELEASE_REASON"
end

# ---- stage 3: repair -----------------------------------------------------------
begin "3 repair"
./pipeline/prepare_accepted.sh
end

# ---- stage 4: load ---------------------------------------------------------------
begin "4 load"
"$PYTHON" pipeline/load_warehouse.py "$DB" staging "$DATA_DIR"
end

# ---- stage 5: reporting layer ----------------------------------------------------
begin "5 reporting layer"
./pipeline/report_layer.sh "$DB"
end

# ---- stage 6: render ---------------------------------------------------------------
begin "6 render"
RENDERED="no"
if [ -f "$REPORT_QMD" ]; then
    quarto render "$REPORT_QMD"
    [ -f "$REPORT_HTML" ] || fail "quarto finished but $REPORT_HTML was not written"
    RENDERED="yes"
    say "rendered $REPORT_HTML from out/"
else
    say "PENDING: $REPORT_QMD not written yet; nothing to render"
fi
end

# ---- stage 7: publish ---------------------------------------------------------------
begin "7 publish"
if [ "$RENDERED" = "yes" ]; then
    # The release is replaced as a whole, so a figure dropped from the report
    # cannot linger on the public page.
    rm -rf "$RELEASE_FIGS"; mkdir -p "$RELEASE_FIGS"
    for F in $FIGURES; do
        [ -f "report/figs/$F" ] || fail "the report did not save report/figs/$F"
        cp "report/figs/$F" "$RELEASE_FIGS/"
    done
    cp "$REPORT_HTML" "$RELEASE_HTML"
    say "published $RELEASE_HTML and $RELEASE_FIGS/ ($FIGURES); commit them with the build so Pages serves this version"
else
    say "PENDING: no rendered report to publish"
fi
end

# ---- stage 8: summary -----------------------------------------------------------------
begin "8 summary"
SUMMARY="out/build_summary.txt"
{
    echo "Ride Knox build summary -- $(stamp)"
    echo "data: $DATA_DIR   database: $DB   log: $LOG"
    echo
    echo "Gate verdicts (out/gate_receipts.csv):"
    tail -n +2 out/gate_receipts.csv | awk -F, '{ sub(".*/", "", $1); printf "  %-26s %-10s %s\n", $1, $7, $8 }'
    echo
    echo "Ledger (out/system_reconciliation.csv): every raw row, one outcome"
    awk -F, 'NR > 1 { if (!($1 in raw)) order[++n] = $1; raw[$1] = $2
                      if ($4 == "loaded") ld[$1] += $5; else ex[$1] += $5 }
             END { for (i = 1; i <= n; i++) { f = order[i]
                       printf "  %-28s %8d raw = %8d loaded + %6d excluded\n", f, raw[f], ld[f], ex[f]
                       R += raw[f]; L += ld[f]; E += ex[f] }
                   printf "  %-28s %8d raw = %8d loaded + %6d excluded\n", "ALL SOURCES", R, L, E }' \
        out/system_reconciliation.csv
    echo
    echo "Warehouse:"
    sqlite3 "$DB" "SELECT '  trips stored     ' || COUNT(*) FROM trips;
                   SELECT '  trips reportable ' || COUNT(*) FROM report_trips;
                   SELECT '  ' || year || ': ' || reportable_trips || ' reportable, ' || first_day || ' to ' || last_trip FROM (
                       SELECT SUBSTR(start_time,1,4) AS year, COUNT(*) AS reportable_trips,
                              MIN(DATE(start_time)) AS first_day, MAX(start_time) AS last_trip
                       FROM report_trips GROUP BY year);"
    echo
    echo "Report: rendered=$RENDERED   published=$([ "$RENDERED" = yes ] && echo "$RELEASE_HTML" || echo "pending")"
    echo
    echo "Stage times:"
    printf '%s' "$STAGE_TIMES"
} > "$SUMMARY"
end
cat "$SUMMARY"
say "build finished in $((SECONDS - BUILD_START))s"
if [ "$RENDERED" != "yes" ]; then
    say "INCOMPLETE: the pipeline rebuilt through stage 5; the report stages are pending"
    exit 3
fi
