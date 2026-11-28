#!/usr/bin/env bash
set -euo pipefail
# intake_gate.sh -- triage every trip CSV in the incoming folder before
# anything is parsed. Final Project stage 2.
#
# Adapted from the Final Project starter pack's gate (header contract, row
# floor, malformed-row and duplicate checks, verdict-by-movement). Changes
# for this repository: a fresh timestamp on every narration line, and no
# dependency on RIDE_KNOX_API_KEY, so a clean clone can run it without the
# vendor secret (pipeline/check_data.sh, the Week 10 validator, needs one).
#
# Why Bash and not Python here: the gate must judge a file that no parser
# has formed an opinion about yet. pandas would crash on August's 9-field
# rows and would silently accept September's swapped column order, because
# it matches columns by name. The gate reads raw text and fails neither way.
#
# A file that passes every check moves to accepted/; a file that fails any
# check moves to quarantine/, reason on stderr. Every verdict is one line in
# out/gate_receipts.csv. Exit 0 = the gate ran. A quarantine is a data fact,
# not a script failure, so build_all.sh continues with what WAS accepted;
# the receipts and stderr carry the alarm.
#
# Usage: ./pipeline/intake_gate.sh [incoming_dir]     (default: incoming)
# Thresholds (environment, with defaults):
#   RIDE_KNOX_MIN_ROWS=15000      a real month runs ~23k-33k rows
#   RIDE_KNOX_MAX_MALFORMED=100   August carries 45 known-defect rows
#   RIDE_KNOX_MAX_DUPES=1000      worst observed: 600 (the 2025 export)

INDIR="${1:-incoming}"
EXPECTED_HEADER="trip_id,start_time,end_time,start_station_id,start_station_name,end_station_id,rider_type,bike_type"
MIN_ROWS="${RIDE_KNOX_MIN_ROWS:-15000}"
MAX_MALFORMED="${RIDE_KNOX_MAX_MALFORMED:-100}"
MAX_DUPES="${RIDE_KNOX_MAX_DUPES:-1000}"

stamp() { date +%Y-%m-%dT%H:%M:%S; }

[ -d "$INDIR" ] || { echo "[$(stamp)] intake_gate: ERROR no incoming directory at $INDIR" >&2; exit 1; }
mkdir -p accepted quarantine out

# an empty inbox is a no-op, not an excuse to blank the last run's receipts
FOUND=0
for F in "$INDIR"/*.csv; do
    [ -f "$F" ] && FOUND=$((FOUND + 1))
done
if [ "$FOUND" -eq 0 ]; then
    echo "[$(stamp)] intake_gate: nothing to triage in $INDIR/"
    exit 0
fi

RECEIPTS="out/gate_receipts.csv"
echo "file,rows,distinct,dupes,malformed,dominant_month,verdict,reason" > "$RECEIPTS"
echo "[$(stamp)] intake_gate: starting on $INDIR/ ($FOUND file(s); floors: rows>=$MIN_ROWS, malformed<=$MAX_MALFORMED, dupes<=$MAX_DUPES)"

for F in "$INDIR"/*.csv; do
    [ -f "$F" ] || continue

    HDR=$(head -1 "$F" | tr -d '\r')
    # awk's NR, not wc -l: a file truncated mid-write has no final newline,
    # and wc -l would not count its last (severed) row
    ROWS=$(tail -n +2 "$F" | awk 'END { print NR }')
    DISTINCT=$(tail -n +2 "$F" | sort -u | awk 'END { print NR }')
    DUPES=$((ROWS - DISTINCT))
    # a well-formed row splits into exactly 8 comma fields
    MALFORMED=$(tail -n +2 "$F" | awk -F',' 'NF != 8' | awk 'END { print NR }')
    # the month the CONTENTS claim (most common YYYY-MM in start_time),
    # not the month the FILENAME claims
    MONTH=$(tail -n +2 "$F" | cut -d, -f2 | cut -c1-7 | sort | uniq -c | sort -rn | head -1 | awk '{print $2}')

    VERDICT="accept"; REASON="ok"
    if [ "$HDR" != "$EXPECTED_HEADER" ]; then
        VERDICT="quarantine"; REASON="header-mismatch"
    elif [ "$ROWS" -lt "$MIN_ROWS" ]; then
        VERDICT="quarantine"; REASON="too-few-rows"
    elif [ "$MALFORMED" -gt "$MAX_MALFORMED" ]; then
        VERDICT="quarantine"; REASON="too-many-malformed"
    elif [ "$DUPES" -gt "$MAX_DUPES" ]; then
        VERDICT="quarantine"; REASON="duplicate-rate"
    fi

    echo "$F,$ROWS,$DISTINCT,$DUPES,$MALFORMED,$MONTH,$VERDICT,$REASON" >> "$RECEIPTS"
    if [ "$VERDICT" = "accept" ]; then
        echo "[$(stamp)] intake_gate: ACCEPT      $F ($ROWS rows, month $MONTH)"
        mv "$F" accepted/
    else
        echo "[$(stamp)] intake_gate: QUARANTINE  $F -- $REASON ($ROWS rows, $MALFORMED malformed, $DUPES dupes)" >&2
        mv "$F" quarantine/
    fi
done

echo "[$(stamp)] intake_gate: done; receipts in $RECEIPTS"
