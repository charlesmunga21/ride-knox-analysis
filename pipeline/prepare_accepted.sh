#!/usr/bin/env bash
set -euo pipefail
# prepare_accepted.sh -- write a repaired staging copy of every accepted file.
# Final Project stage 3. Raw files are never modified: every repair happens
# on a stream into staging/, and every changed row is counted.
#
# One known vendor defect is repaired here, in the shell, BEFORE Python:
#   The August unquoted-comma bug. "Market Square, Downtown" splits the
#   station-name field into two, giving the row 9 fields, and pandas refuses
#   the whole file ("Expected 8 fields in line 282, saw 9"). One targeted sed,
#   anchored on the surrounding commas, restores the directory name.
#   Repairing keeps 45 real trips. Excluding them is defensible but discards
#   data (see TOOL-DEFENSE.md).
#
# Deliberately NOT done here (unlike the starter pack): a structural
# awk 'NF == 8' filter. The severed final row of the truncated October file
# is passed through on purpose, so the SQL intake rules label it
# 'missing_field' and the ledger counts it against the RAW file. Filtering
# it here would make it vanish before the ledger ever sees it.
#
# Output: staging/<name>.csv per accepted file, and one line per file in
# out/prepare_receipts.csv. The script dies if a staged copy has a different
# row count from its accepted file (a repair must change rows, never drop them).

stamp() { date +%Y-%m-%dT%H:%M:%S; }

mkdir -p staging out
RECEIPTS="out/prepare_receipts.csv"
echo "file,raw_rows,repaired_rows,staged_rows" > "$RECEIPTS"

FOUND=0
for F in accepted/*.csv; do
    [ -f "$F" ] || continue
    FOUND=$((FOUND + 1))
    NAME=$(basename "$F")
    # awk's NR, not wc -l: a truncated file has no final newline
    RAW=$(tail -n +2 "$F" | awk 'END { print NR }')
    REPAIRED=$(tail -n +2 "$F" | grep -c ',Market Square, Downtown,' || true)

    head -1 "$F" > "staging/$NAME"
    tail -n +2 "$F" | sed 's/,Market Square, Downtown,/,Market Square,/' >> "staging/$NAME"

    STAGED=$(tail -n +2 "staging/$NAME" | awk 'END { print NR }')
    if [ "$STAGED" -ne "$RAW" ]; then
        echo "[$(stamp)] prepare_accepted: ERROR $NAME staged $STAGED rows from $RAW raw" >&2
        exit 1
    fi
    echo "$NAME,$RAW,$REPAIRED,$STAGED" >> "$RECEIPTS"
    echo "[$(stamp)] prepare_accepted: staged $NAME ($RAW rows, $REPAIRED repaired)"
done

[ "$FOUND" -gt 0 ] || echo "[$(stamp)] prepare_accepted: nothing in accepted/ to stage"
echo "[$(stamp)] prepare_accepted: done; receipts in $RECEIPTS"
