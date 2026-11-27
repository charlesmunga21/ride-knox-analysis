--
-- extracts.sql  |  the SQL -> R handoff (Final Project stage 5)
--
-- Run by pipeline/report_layer.sh with the sqlite3 command-line shell,
-- from the repository root, AFTER views.sql:
--     sqlite3 -bail "$DB" "PRAGMA foreign_keys = ON;" ".read sql/extracts.sql"
--
-- Every number in the annual report starts life in one of these files.
-- The report reads out/*.csv and NOTHING else: no raw file, no database
-- connection, no typed-in number. Delete out/ and the database, and the
-- report cannot render, which is exactly the dependency a real handoff
-- creates (the broken-handoff test).
--
-- Rules carried over from reports.sql:
--   every trip count reads report_trips, the one definition of a
--     reportable trip (views.sql)
--   member vs non-member comes from rider_types.segment (Definition B),
--     so "a Day Pass rider is a non-member" is a join, not a CASE typed
--     into each query. 2025 has no Day Pass, so only the segment compares
--     like with like across the two years
--   capacity denominators come from docks_by_year, never typed in
--
-- Unlike load.sql, this file uses sqlite3 dot-commands (.once, .mode),
-- so it is run by the shell, not split by the notebook's reader.
--

.bail on
PRAGMA foreign_keys = ON;
.mode csv
.headers on


-- 1. DAILY TRIPS BY SEGMENT: the Integration Question's left table.
--    One row per day with at least one reportable trip. casual and
--    day_pass are shown for transparency, non_member is their sum by
--    definition (segment), and that is the column the model uses.
.once out/daily_segments.csv
SELECT DATE(t.start_time)                                   AS date,
       SUM(CASE WHEN r.segment = 'member'     THEN 1 ELSE 0 END) AS member,
       SUM(CASE WHEN t.rider_type = 'casual'  THEN 1 ELSE 0 END) AS casual,
       SUM(CASE WHEN t.rider_type = 'day_pass' THEN 1 ELSE 0 END) AS day_pass,
       SUM(CASE WHEN r.segment = 'non_member' THEN 1 ELSE 0 END) AS non_member,
       COUNT(*)                                             AS total
FROM report_trips AS t
JOIN rider_types AS r ON r.rider_type = t.rider_type
GROUP BY DATE(t.start_time)
ORDER BY date;


-- 2. AUDITED WEATHER: the Integration Question's right table.
--    One row per date already (PRIMARY KEY). A sentinel day's precip is
--    NULL, so it lands in the CSV as a blank and read_csv() sees NA,
--    never -99.9.
.once out/weather_daily.csv
SELECT date, tmax_f, tmin_f, precip_in
FROM weather
ORDER BY date;


-- 3. MONTHLY TRIPS BY PRODUCT: the two-year picture. Counted by the month
--    a trip STARTS in, never by the delivery file it arrived in.
.once out/monthly_by_product.csv
SELECT SUBSTR(t.start_time, 1, 4) AS year,
       SUBSTR(t.start_time, 1, 7) AS month,
       t.rider_type,
       r.segment,
       COUNT(*)                   AS trips
FROM report_trips AS t
JOIN rider_types AS r ON r.rider_type = t.rider_type
GROUP BY year, month, t.rider_type, r.segment
ORDER BY month, t.rider_type;


-- 4. CAPACITY BY YEAR: departures per dock with the docks of THAT year.
--    Starts from docks_by_year so a station with docks but no departures
--    still appears (with 0), and a station that did not exist yet (S25 in
--    2025) does not. NULLIF guards a future closure (docks = 0).
.once out/capacity_by_year.csv
SELECT d.year,
       d.station_id,
       s.station_name,
       COALESCE(dep.departures, 0)                                    AS departures,
       d.docks,
       ROUND(COALESCE(dep.departures, 0) * 1.0 / NULLIF(d.docks, 0), 1) AS per_dock
FROM docks_by_year AS d
JOIN stations AS s ON s.station_id = d.station_id
LEFT JOIN (SELECT SUBSTR(start_time, 1, 4) AS year,
                  start_station_id,
                  COUNT(*) AS departures
           FROM report_trips
           GROUP BY year, start_station_id) AS dep
  ON dep.year = d.year AND dep.start_station_id = d.station_id
ORDER BY d.year, per_dock DESC;


-- 5. COVERAGE: what each year actually contains. last_trip shows where the
--    truncated October delivery stops, which is the coverage caveat every
--    2026 total carries.
.once out/coverage.csv
SELECT SUBSTR(start_time, 1, 4)          AS year,
       MIN(DATE(start_time))             AS first_day,
       MAX(DATE(start_time))             AS last_day,
       MAX(start_time)                   AS last_trip,
       COUNT(DISTINCT DATE(start_time))  AS days_with_trips,
       COUNT(*)                          AS reportable_trips
FROM report_trips
GROUP BY year
ORDER BY year;


-- 6. VIEW EXCLUSIONS: trips the warehouse STORED but the view does not
--    report, by year and reason. Computed as trips NOT IN report_trips,
--    so the thresholds still live only in views.sql. The labels just name
--    which side of the window each excluded trip fell on.
.once out/view_exclusions.csv
SELECT SUBSTR(t.start_time, 1, 4) AS year,
       CASE WHEN (julianday(t.end_time) - julianday(t.start_time)) * 1440 < 1
            THEN 'under_1_minute' ELSE 'over_24_hours' END AS reason,
       COUNT(*) AS trips
FROM trips AS t
WHERE t.trip_id NOT IN (SELECT trip_id FROM report_trips)
GROUP BY year, reason
ORDER BY year, reason;
