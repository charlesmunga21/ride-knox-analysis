#!/usr/bin/env bash
set -euo pipefail
# release_quarantine.sh -- move ONE named file from quarantine/ to accepted/
# and record the override in out/gate_receipts.csv. Final Project stage 2b.
#
# Policy-as-code (adapted from the Final Project starter pack): the gate's
# verdict stays in the receipts, and the human decision to overrule it is
# just as visible, as a 'released' line with its reason. build_all.sh calls
# this exactly once, for the truncated October delivery: the gate is right
# that it is short (it stops on 2026-10-11 at 17:31), and the release is
# right because the rows it does carry are real trips. The coverage caveat
# is handled downstream: October is reported as partial, and the
# Integration Question's window ends 2026-09-30, before October begins.
#
# Usage: ./pipeline/release_quarantine.sh <filename> "<reason>"

FILE="${1:?usage: release_quarantine.sh <filename> <reason>}"
REASON="${2:?usage: release_quarantine.sh <filename> <reason>}"

stamp() { date +%Y-%m-%dT%H:%M:%S; }

if [ -f "accepted/$FILE" ]; then
    echo "[$(stamp)] release_quarantine: $FILE already in accepted/ (re-run); nothing to do"
    exit 0
fi
[ -f "quarantine/$FILE" ] || { echo "[$(stamp)] release_quarantine: ERROR quarantine/$FILE not found" >&2; exit 1; }
[ -f out/gate_receipts.csv ] || { echo "[$(stamp)] release_quarantine: ERROR no gate receipts; run intake_gate.sh first" >&2; exit 1; }

mv "quarantine/$FILE" accepted/
echo "quarantine/$FILE,,,,,,released,$REASON" >> out/gate_receipts.csv
echo "[$(stamp)] release_quarantine: RELEASED $FILE from quarantine -- $REASON"
