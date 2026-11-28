#!/usr/bin/env bash
set -euo pipefail
# report_layer.sh -- build the reporting layer and the SQL -> R handoff.
# Final Project stage 5.
#
#   1. sql/views.sql     report_trips (the one definition of a reportable
#                        trip) and docks_by_year (year-correct capacity)
#   2. sql/extracts.sql  six CSVs into out/, the ONLY files the R report
#                        reads
#
# Every sqlite3 connection opens with PRAGMA foreign_keys = ON and -bail,
# so the first SQL error stops the stage with a non-zero exit. Both are
# passed as separate arguments ("PRAGMA ..." ".read file"): the Windows
# sqlite3 3.53 build silently skips the input when -cmd is combined with
# redirected stdin, which would let the stage "succeed" having done nothing.
# Afterwards each extract must exist and hold at least one data row, or the
# stage fails here instead of letting R render a report from an empty file.
#
# Usage: ./pipeline/report_layer.sh [db_path]
#        (default: $RIDE_KNOX_DB, else ride_knox_wh.db). Run from the
#        repository root: extracts are written to out/.

DB="${1:-${RIDE_KNOX_DB:-ride_knox_wh.db}}"
EXTRACTS="daily_segments weather_daily monthly_by_product capacity_by_year coverage view_exclusions"

stamp() { date +%Y-%m-%dT%H:%M:%S; }
command -v sqlite3 >/dev/null || { echo "[$(stamp)] report_layer: ERROR sqlite3 not on PATH" >&2; exit 1; }
[ -f "$DB" ] || { echo "[$(stamp)] report_layer: ERROR no database at $DB; run the loader first" >&2; exit 1; }
mkdir -p out

sqlite3 -bail "$DB" "PRAGMA foreign_keys = ON;" ".read sql/views.sql"
echo "[$(stamp)] report_layer: views built (report_trips, docks_by_year)"

for E in $EXTRACTS; do rm -f "out/$E.csv"; done      # never report a stale extract
sqlite3 -bail "$DB" "PRAGMA foreign_keys = ON;" ".read sql/extracts.sql"

for E in $EXTRACTS; do
    F="out/$E.csv"
    [ -f "$F" ] || { echo "[$(stamp)] report_layer: ERROR $F was not written" >&2; exit 1; }
    ROWS=$(tail -n +2 "$F" | awk 'END { print NR }')
    [ "$ROWS" -gt 0 ] || { echo "[$(stamp)] report_layer: ERROR $F has no data rows" >&2; exit 1; }
    echo "[$(stamp)] report_layer: extract $F ($ROWS rows)"
done
echo "[$(stamp)] report_layer: done; the report may now read out/"
