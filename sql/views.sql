-- 
-- views.sql  |  the reporting view
-- 
-- Run by project.ipynb, Part D.

-- report_trips is the ONE definition of "a trip that belongs in a
-- report". Every report in reports.sql reads from it, so three analysts
-- get one number instead of three opinions (Module 8).

-- What the schema already refused never reaches trips: duplicates,
-- test-station rows, trips ending before they start, blank start times.
-- This view only removes the IMPLAUSIBLE rows the schema stored on
-- purpose. Thresholds, and why:
--   >= 1 minute     shorter is a dock fumble or an instant re-dock, not
--                   a ride. 2025 had none, the 2026 vendor files have a
--                   few hundred, which is why the floor matters now.
--   <= 1440 minutes (24 h) longer is a bike nobody docked, an
--                   operations problem rather than a ride (Module 3/8).
--   end_time NULL   KEPT. The January 2026 app bug lost the end time of
--                   real trips. They count as trips, but their
--                   duration_min is NULL, so AVG() and the duration
--                   filters simply skip them.
-- The same thresholds apply to every year, so year-over-year
-- comparisons compare like with like, so that they match the Python project (M1-M4).

-- The view is a filter over ONE table on purpose: whether a trip is
-- reportable depends on the trip alone. Facts about the product
-- (segment) are joined from rider_types(since they change over time) by the reports that need them.
-- Keeping the view join-free means every column a report reads from it
-- comes from trips, so the planner can merge the view into each report
-- and use the start_time indexes on trips (Part E).



-- name: drop_report_trips
-- Lets the reporting stage be re-run on an existing database without
-- "view already exists". A view holds no data, so dropping it loses nothing.
DROP VIEW IF EXISTS report_trips;


-- name: create_report_trips
CREATE VIEW report_trips AS
SELECT trip_id,
       start_time,
       end_time,
       start_station_id,
       end_station_id,
       rider_type,
       bike_type,
       source_file,
       ROUND((julianday(end_time) - julianday(start_time)) * 1440, 1) AS duration_min
FROM trips
WHERE end_time IS NULL
   OR (julianday(end_time) - julianday(start_time)) * 1440 BETWEEN 1 AND 1440;



-- name: drop_docks_by_year
DROP VIEW IF EXISTS docks_by_year;


-- name: create_docks_by_year
-- YEAR-CORRECT CAPACITY (Final Project). docks_asof in reports.sql reads
-- the capacity history on one date passed in as a parameter. This view
-- reads it once per year that has trips, so per-dock numbers for 2025 use
-- the docks of 2025 and per-dock numbers for 2026 use the docks of 2026,
-- and no dock count or year is ever typed into a report.
--   which years   every year present in trips, derived, never listed
--   which date    1 July, mid-season. S06 and S08 grew from 24 to 32 docks
--                 on 2026-02-15, so 2026 reads 32 and 2025 reads 24.
--                 S25 opened 2026-03-01, so it has no 2025 row at all
--                 (it did not exist), which is correct, not missing.
CREATE VIEW docks_by_year AS
SELECT y.year,
       d.station_id,
       d.docks,
       d.effective_from
FROM (SELECT DISTINCT SUBSTR(start_time, 1, 4) AS year FROM trips) AS y
JOIN station_docks AS d
  ON d.effective_from = (SELECT MAX(d2.effective_from)
                         FROM station_docks AS d2
                         WHERE d2.station_id = d.station_id
                           AND d2.effective_from <= y.year || '-07-01');
