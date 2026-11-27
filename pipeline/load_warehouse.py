#!/usr/bin/env python3
"""
load_warehouse.py -- rebuild the Ride Knox warehouse from the staged files.
Final Project stage 4. The only code that writes to the database.

This is project.ipynb's SQL-module loader, moved out of the notebook so a
build script can run it unattended. The rules are unchanged and still live
in SQL: sql/schema.sql creates the tables, sql/load.sql seeds the reference
data and runs the SAME normalize -> rule -> migrate -> mark pipeline for
every delivery. Python only moves files into staging tables, runs the named
statements in order, and refuses to continue when the arithmetic is wrong.

Philosophy (from the SQL module project, kept on purpose): constraints
refuse the IMPOSSIBLE (an end at or before the start, a missing start time,
an unknown station) and store the IMPLAUSIBLE for the reporting view to
judge. Totals therefore differ from the starter pack's anchors by exactly
the refused rows, all of which the ledger names.

Usage: python pipeline/load_warehouse.py <db_path> <staging_dir> <data_dir>
       data_dir supplies stations.xlsx, stations_2026.xlsx and
       weather_knoxville_daily.csv. Run from the repository root (receipts
       are read from and written to out/).

Exit codes: 0 = loaded and every file closes to the row; 1 = anything else.
"""

import csv
import sqlite3
import sys
import time
from pathlib import Path

import pandas as pd

REPO = Path(__file__).resolve().parent.parent
SQL_DIR = REPO / "sql"
OUT = Path("out")

REFERENCE = ["seed_rider_types", "seed_bike_types", "seed_outcome_codes",
             "load_stations", "load_docks_baseline", "load_capacity_events",
             # July decision, applied to the whole rebuild: bike_types carries
             # introduced_on, so rule_before_launch still refuses any cargo
             # trip dated before the pilot began
             "register_cargo"]
STATION_FILES = {"stg_stations_2025": "stations.xlsx",
                 "stg_stations_2026": "stations_2026.xlsx"}
WEATHER_FILE = "weather_knoxville_daily.csv"


def say(msg):
    print(f"[{time.strftime('%Y-%m-%dT%H:%M:%S')}] load_warehouse: {msg}", flush=True)


def die(msg):
    print(f"[{time.strftime('%Y-%m-%dT%H:%M:%S')}] load_warehouse: ERROR {msg}",
          file=sys.stderr, flush=True)
    sys.exit(1)


def sql_file(name):
    """Read sql/<name>.sql into {statement name: statement} (project.ipynb's
    reader). Each statement starts with a '-- name:' line and ends with ';'.
    Comment lines are dropped so sqlite3 sees the statement's first keyword."""
    statements = {}
    with open(SQL_DIR / f"{name}.sql", encoding="utf-8") as f:
        chunks = f.read().split(";")
    for chunk in chunks:
        lines = chunk.splitlines()
        names = [l.split("name:")[1].strip() for l in lines if l.strip().startswith("-- name:")]
        if names:
            body = [l for l in lines if l.strip() and not l.strip().startswith("--")]
            statements[names[0]] = "\n".join(body)
    return statements


def stage_trips(con, path):
    """Land one staged trip file in intake, untouched: every value as text,
    blanks become NULL, plus the file name and the row number."""
    raw = pd.read_csv(path, dtype=str)
    raw.insert(0, "source_file", path.name)
    raw.insert(1, "raw_row", range(1, len(raw) + 1))
    raw.to_sql("intake", con, if_exists="append", index=False,
               method="multi", chunksize=2000)
    return len(raw)


def read_receipts(name, key):
    p = OUT / name
    if not p.exists():
        die(f"{p} not found; run the earlier stages first")
    with open(p, newline="") as fh:
        return {Path(r[key]).name: r for r in csv.DictReader(fh)}


def content_month(path):
    """Dominant YYYY-MM of start_time: the month the CONTENTS claim, so the
    load order never depends on how files happen to be named."""
    m = pd.read_csv(path, dtype=str, usecols=["start_time"])["start_time"].dropna().str[:7].mode()
    return m.iloc[0] if len(m) else "9999-99"


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    db_path, staging, data_dir = (Path(a) for a in sys.argv[1:])
    for need in [staging, *(data_dir / f for f in [*STATION_FILES.values(), WEATHER_FILE])]:
        if not need.exists():
            die(f"missing input {need}")

    prepare = read_receipts("prepare_receipts.csv", "file")
    gate = read_receipts("gate_receipts.csv", "file")

    if db_path.exists():
        db_path.unlink()                      # the database is a build product
    con = sqlite3.connect(db_path)
    con.isolation_level = None                # BEGIN / COMMIT behave as written
    con.execute("PRAGMA foreign_keys = ON")
    if con.execute("PRAGMA foreign_keys").fetchone()[0] != 1:
        die("foreign keys are OFF")

    SCHEMA, LOAD, RECON = sql_file("schema"), sql_file("load"), sql_file("reconciliation")
    PIPELINE = [n for n in LOAD if n.startswith(("normalize_", "rule_"))]

    for stmt in SCHEMA.values():
        con.execute(stmt)
    say(f"schema: {len(SCHEMA)} tables created; foreign_keys = ON")

    # ---- reference data ------------------------------------------------
    for table, fname in STATION_FILES.items():
        pd.read_excel(data_dir / fname).to_sql(table, con, index=False)
    for name in REFERENCE:
        con.execute(LOAD[name])
    n_st = con.execute("SELECT COUNT(*) FROM stations").fetchone()[0]
    n_dk = con.execute("SELECT COUNT(*) FROM station_docks").fetchone()[0]
    say(f"reference: {n_st} stations, {n_dk} dock-history rows, rider/bike lookups seeded")

    ledger = []                               # (source, raw_rows, outcome, action, rows, note)

    # ---- weather, audited at the door ------------------------------------
    wx = pd.read_csv(data_dir / WEATHER_FILE)
    wx.to_sql("stg_weather", con, index=False)
    raw_wx = len(wx)
    sentinels = con.execute("SELECT COUNT(*) FROM stg_weather WHERE precip_in <= -99").fetchone()[0]
    try:
        con.execute(LOAD["wx_load"])
    except sqlite3.IntegrityError as e:
        clash = con.execute(
            "SELECT date FROM (SELECT DISTINCT * FROM stg_weather) GROUP BY date HAVING COUNT(*) > 1"
        ).fetchall()
        die(f"weather refused ({e}): duplicate dates disagree on {[d for (d,) in clash]}")
    loaded_wx = con.execute("SELECT COUNT(*) FROM weather").fetchone()[0]
    dup_wx = raw_wx - loaded_wx
    say(f"weather: {raw_wx} raw = {loaded_wx} loaded + {dup_wx} duplicate-date copies; "
        f"{sentinels} precip sentinels stored as NULL")
    ledger.append((WEATHER_FILE, raw_wx, "loaded", "loaded", loaded_wx,
                   f"{sentinels} precip sentinels stored as NULL (days kept)"))
    ledger.append((WEATHER_FILE, raw_wx, "duplicate_date_copy", "rejected", dup_wx, ""))

    # ---- trips: one delivery at a time, chronological by content -------
    files = sorted(staging.glob("*.csv"), key=lambda p: (content_month(p), p.name))
    if not files:
        die(f"no staged trip files in {staging}")
    for path in files:
        if path.name not in prepare:
            die(f"{path.name} has no line in out/prepare_receipts.csv")
        raw_rows = int(prepare[path.name]["raw_rows"])
        staged = stage_trips(con, path)
        if staged != raw_rows:              # pandas must see every row awk saw
            die(f"{path.name}: pandas read {staged} rows, the raw file has {raw_rows}")

        for name in PIPELINE:
            con.execute(LOAD[name])
        predicted = con.execute(
            "SELECT COUNT(*) FROM intake WHERE outcome IS NULL AND source_file = ?",
            (path.name,)).fetchone()[0]
        con.execute("BEGIN")
        inserted = con.execute(LOAD["migrate_trips"]).rowcount
        if inserted != predicted:
            con.execute("ROLLBACK")
            die(f"{path.name}: predicted {predicted} inserts, migrate_trips made {inserted}; rolled back")
        con.execute(LOAD["mark_loaded"])
        con.execute("COMMIT")

        rows = con.execute(
            """SELECT i.outcome, o.action, COUNT(*) FROM intake AS i
               JOIN outcome_codes AS o ON o.outcome = i.outcome
               WHERE i.source_file = ? GROUP BY i.outcome, o.action ORDER BY o.rule_order""",
            (path.name,)).fetchall()
        for outcome, action, n in rows:
            ledger.append((path.name, raw_rows, outcome, action, n, ""))
        parts = ", ".join(f"{n} {o}" for o, a, n in rows if o != "loaded")
        say(f"{path.name} [{content_month(path)}]: {raw_rows} raw = {inserted} loaded"
            f"{' + ' + parts if parts else ''}")

    # ---- files the gate quarantined and nobody released ----------------
    released = {Path(r["file"]).name for r in gate.values() if r["verdict"] == "released"}
    with open(OUT / "gate_receipts.csv", newline="") as fh:
        for r in csv.DictReader(fh):
            name = Path(r["file"]).name
            if r["verdict"] == "quarantine" and name not in released:
                ledger.append((name, int(r["rows"]), f"quarantined_file_{r['reason']}",
                               "quarantined", int(r["rows"]), "whole file held at the gate; never staged"))
                say(f"{name}: {r['rows']} raw = 0 loaded + {r['rows']} held at the gate ({r['reason']})")

    # ---- closure: every raw row of every source, exactly one outcome ---
    closure = pd.read_sql(RECON["closure"], con)
    bad = closure[(closure["unlabeled"] != 0) | (closure["accounted_for"] != closure["raw_rows"])
                  | (closure["loaded"] != closure["rows_in_trips"].fillna(0))]
    if len(bad):
        die("intake closure fails:\n" + bad.to_string(index=False))
    totals = {}
    for src, raw, _, _, n, _ in ledger:
        totals.setdefault(src, [raw, 0])[1] += n
    for src, (raw, accounted) in totals.items():
        if raw != accounted:
            die(f"ledger does not close for {src}: {raw} raw, {accounted} accounted for")
    orphans = con.execute(RECON["fk_audit"]).fetchall()
    if orphans:
        die(f"{len(orphans)} foreign-key violations")

    OUT.mkdir(exist_ok=True)
    with open(OUT / "system_reconciliation.csv", "w", newline="") as fh:
        w = csv.writer(fh, lineterminator="\n")
        w.writerow(["source_file", "raw_rows", "outcome", "action", "rows", "note"])
        w.writerows(ledger)

    con.execute("DROP TABLE IF EXISTS stg_weather")
    raw_all = sum(r for r, _ in totals.values())
    loaded_all = sum(n for _, _, _, a, n, _ in ledger if a == "loaded")
    by_year = dict(con.execute(
        "SELECT SUBSTR(start_time, 1, 4), COUNT(*) FROM trips GROUP BY 1").fetchall())
    say(f"closure OK for {len(totals)} source files: {raw_all:,} raw rows = "
        f"{loaded_all:,} loaded + {raw_all - loaded_all:,} named exclusions")
    say(f"warehouse: {sum(by_year.values()):,} trips "
        + ", ".join(f"{y}: {n:,}" for y, n in sorted(by_year.items()))
        + f"; ledger in {OUT / 'system_reconciliation.csv'}")
    con.close()


if __name__ == "__main__":
    main()
