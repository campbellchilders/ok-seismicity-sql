-- ============================================================
-- 04_load_and_clean.sql
-- Cleans staging data and loads the final tables.
-- Run after 03_final_tables.sql (tables must be empty).
-- Analysis window: 2006-2023 (the years both sources share).
-- ============================================================

USE ok_seismicity;

-- ============================================================
-- 1. T_County: official list of Oklahoma's 77 counties.
--    The codes match the county segment of API well numbers.
--    The source files' county-name columns were inconsistent
--    (typos, "STATEWIDE", "NOT DENOTED"), so the official list is used.
-- ============================================================
INSERT INTO T_County (CountyCode, CountyName) VALUES
('001','ADAIR'),('003','ALFALFA'),('005','ATOKA'),('007','BEAVER'),('009','BECKHAM'),
('011','BLAINE'),('013','BRYAN'),('015','CADDO'),('017','CANADIAN'),('019','CARTER'),
('021','CHEROKEE'),('023','CHOCTAW'),('025','CIMARRON'),('027','CLEVELAND'),('029','COAL'),
('031','COMANCHE'),('033','COTTON'),('035','CRAIG'),('037','CREEK'),('039','CUSTER'),
('041','DELAWARE'),('043','DEWEY'),('045','ELLIS'),('047','GARFIELD'),('049','GARVIN'),
('051','GRADY'),('053','GRANT'),('055','GREER'),('057','HARMON'),('059','HARPER'),
('061','HASKELL'),('063','HUGHES'),('065','JACKSON'),('067','JEFFERSON'),('069','JOHNSTON'),
('071','KAY'),('073','KINGFISHER'),('075','KIOWA'),('077','LATIMER'),('079','LE FLORE'),
('081','LINCOLN'),('083','LOGAN'),('085','LOVE'),('087','MCCLAIN'),('089','MCCURTAIN'),
('091','MCINTOSH'),('093','MAJOR'),('095','MARSHALL'),('097','MAYES'),('099','MURRAY'),
('101','MUSKOGEE'),('103','NOBLE'),('105','NOWATA'),('107','OKFUSKEE'),('109','OKLAHOMA'),
('111','OKMULGEE'),('113','OSAGE'),('115','OTTAWA'),('117','PAWNEE'),('119','PAYNE'),
('121','PITTSBURG'),('123','PONTOTOC'),('125','POTTAWATOMIE'),('127','PUSHMATAHA'),('129','ROGER MILLS'),
('131','ROGERS'),('133','SEMINOLE'),('135','SEQUOYAH'),('137','STEPHENS'),('139','TEXAS'),
('141','TILLMAN'),('143','TULSA'),('145','WAGONER'),('147','WASHINGTON'),('149','WASHITA'),
('151','WOODS'),('153','WOODWARD');
-- Expected: 77 rows

-- ============================================================
-- 2. T_WellType: distinct codes from the data.
--    UPPER() merges case variants (e.g. '2RIn' and '2RIN').
-- ============================================================
INSERT INTO T_WellType (WellTypeCode)
SELECT DISTINCT UPPER(TRIM(well_type))
FROM stg_inj_modern
WHERE well_type IS NOT NULL
  AND LEFT(report_year, 4) BETWEEN '2011' AND '2023';

UPDATE T_WellType
SET IsDisposal = TRUE
WHERE WellTypeCode IN ('2DNC', '2DCM', '2D', 'SWD');

UPDATE T_WellType
SET WellTypeDesc = CASE WellTypeCode
    WHEN '2RIN' THEN 'Class II enhanced recovery injection'
    WHEN '2R'   THEN 'Class II enhanced recovery (general)'
    WHEN '2DNC' THEN 'Class II disposal, non-commercial'
    WHEN '2DCM' THEN 'Class II disposal, commercial'
    WHEN '2D'   THEN 'Class II disposal (general)'
    WHEN 'SWD'  THEN 'Saltwater disposal'
    WHEN 'OIL'  THEN 'Oil well'
    WHEN 'GAS'  THEN 'Gas well'
    WHEN 'DRY'  THEN 'Dry hole'
    WHEN 'WSW'  THEN 'Water supply well'
    ELSE NULL
END;
-- Expected: 22 rows, 4 flagged as disposal

-- ============================================================
-- 3. T_Operator: distinct operator names (trimmed, uppercased).
--    Limitation: some companies appear under slightly different spellings.
-- ============================================================
INSERT INTO T_Operator (OperatorName)
SELECT DISTINCT UPPER(TRIM(operator_name))
FROM stg_inj_modern
WHERE operator_name IS NOT NULL
  AND LEFT(report_year, 4) BETWEEN '2011' AND '2023';
-- Expected: 2,050 rows

-- ============================================================
-- 4. T_Region: 3x3 grid. Match rule: Min inclusive, Max exclusive,
--    so a point on a boundary lands in exactly one region.
-- ============================================================
INSERT INTO T_Region (RegionName, MinLatitude, MaxLatitude, MinLongitude, MaxLongitude) VALUES
('Northwest',     36.0, 37.1, -103.1, -98.5),
('North-Central', 36.0, 37.1,  -98.5, -96.5),
('Northeast',     36.0, 37.1,  -96.5, -94.3),
('West-Central',  35.0, 36.0, -103.1, -98.5),
('Central',       35.0, 36.0,  -98.5, -96.5),
('East-Central',  35.0, 36.0,  -96.5, -94.3),
('Southwest',     33.5, 35.0, -103.1, -98.5),
('South-Central', 33.5, 35.0,  -98.5, -96.5),
('Southeast',     33.5, 35.0,  -96.5, -94.3);

-- ============================================================
-- 5. T_Well
-- ============================================================

-- 5a. Wells from 2011-2023: keep each well's most recent record.
--     County comes from the API code (more reliable than the name column).
--     Coordinates outside Oklahoma (bad data) are set to NULL.
INSERT INTO T_Well (API_Number, WellName, WellNumber, CountyID, WellTypeID,
                    Latitude, Longitude, FormationName, IsArbuckle)
WITH ranked AS (
    SELECT s.*,
           ROW_NUMBER() OVER (PARTITION BY api
                              ORDER BY report_year DESC, modify_date DESC) AS rn
    FROM stg_inj_modern s
    WHERE api IS NOT NULL
      AND LEFT(report_year, 4) BETWEEN '2011' AND '2023'
)
SELECT r.api,
       TRIM(r.well_name),
       TRIM(r.well_number),
       c.CountyID,
       wt.WellTypeID,
       CASE WHEN CAST(r.lat AS DOUBLE) BETWEEN 33.5 AND 37.1
             AND CAST(r.lon AS DOUBLE) BETWEEN -103.1 AND -94.3
            THEN CAST(r.lat AS DOUBLE) END,
       CASE WHEN CAST(r.lat AS DOUBLE) BETWEEN 33.5 AND 37.1
             AND CAST(r.lon AS DOUBLE) BETWEEN -103.1 AND -94.3
            THEN CAST(r.lon AS DOUBLE) END,
       TRIM(r.permit_formation_name),
       COALESCE(UPPER(r.permit_formation_name) LIKE '%ARBUCKLE%', FALSE)
FROM ranked r
JOIN T_County c         ON c.CountyCode = SUBSTRING(r.api, 3, 3)
LEFT JOIN T_WellType wt ON wt.WellTypeCode = UPPER(TRIM(r.well_type))
WHERE r.rn = 1;
-- Expected: 13,750 rows

-- 5b. Wells that appear only in 2006-2010.
--     Rebuild the 10-digit API: '35' (Oklahoma) + 3-digit county + 5-digit well number.
INSERT INTO T_Well (API_Number, WellName, WellNumber, CountyID, Latitude, Longitude)
WITH legacy AS (
    SELECT CONCAT('35', LPAD(TRIM(api_county), 3, '0'), LPAD(TRIM(api_number), 5, '0')) AS api,
           lease_name, well_number, latitude, longitude,
           ROW_NUMBER() OVER (
               PARTITION BY CONCAT('35', LPAD(TRIM(api_county), 3, '0'), LPAD(TRIM(api_number), 5, '0'))
               ORDER BY report_year DESC) AS rn
    FROM stg_inj_legacy
    WHERE report_year BETWEEN '2006' AND '2010'      -- drops 33 rows with typo years (e.g. 2170)
)
SELECT l.api,
       TRIM(l.lease_name),
       TRIM(l.well_number),
       c.CountyID,
       CAST(l.latitude AS DOUBLE),
       CAST(l.longitude AS DOUBLE)
FROM legacy l
JOIN T_County c ON c.CountyCode = SUBSTRING(l.api, 3, 3)
WHERE l.rn = 1
  AND NOT EXISTS (SELECT 1 FROM T_Well w WHERE w.API_Number = l.api);
-- Expected: 1,067 rows (14,817 wells total)

-- 5c. Assign regions
UPDATE T_Well w
JOIN T_Region r
  ON  w.Latitude  >= r.MinLatitude  AND w.Latitude  < r.MaxLatitude
  AND w.Longitude >= r.MinLongitude AND w.Longitude < r.MaxLongitude
SET w.RegionID = r.RegionID;

-- ============================================================
-- 6. T_InjectionMonthly (2011-2023)
--    a) Remove exact double-submissions (DISTINCT)
--    b) Exclude gas injection (measured in cubic feet, not barrels)
--    c) Unpivot 12 month columns into rows; keep volume > 0 only
--    d) Combine half-year reports and mid-year operator changes:
--       sum volume per well-month; month goes to the operator with the larger volume
--    e) Pressure over 10,000 PSI treated as a typo (NULL)
-- ============================================================
DROP TABLE IF EXISTS stg_inj_long;

CREATE TABLE stg_inj_long AS
SELECT *
FROM (
    SELECT d.api,
           d.operator_name,
           DATE_ADD(MAKEDATE(CAST(d.yr AS UNSIGNED), 1), INTERVAL m.mon - 1 MONTH) AS report_month,
           CAST(CASE m.mon
                WHEN 1 THEN d.jan_vol  WHEN 2 THEN d.feb_vol  WHEN 3 THEN d.mar_vol
                WHEN 4 THEN d.apr_vol  WHEN 5 THEN d.may_vol  WHEN 6 THEN d.jun_vol
                WHEN 7 THEN d.jul_vol  WHEN 8 THEN d.aug_vol  WHEN 9 THEN d.sep_vol
                WHEN 10 THEN d.oct_vol WHEN 11 THEN d.nov_vol WHEN 12 THEN d.dec_vol
           END AS DOUBLE) AS vol,
           CAST(CASE m.mon
                WHEN 1 THEN d.jan_psi  WHEN 2 THEN d.feb_psi  WHEN 3 THEN d.mar_psi
                WHEN 4 THEN d.apr_psi  WHEN 5 THEN d.may_psi  WHEN 6 THEN d.jun_psi
                WHEN 7 THEN d.jul_psi  WHEN 8 THEN d.aug_psi  WHEN 9 THEN d.sep_psi
                WHEN 10 THEN d.oct_psi WHEN 11 THEN d.nov_psi WHEN 12 THEN d.dec_psi
           END AS DOUBLE) AS psi
    FROM (
        SELECT DISTINCT api, LEFT(report_year, 4) AS yr, UPPER(TRIM(operator_name)) AS operator_name,
               jan_vol, jan_psi, feb_vol, feb_psi, mar_vol, mar_psi, apr_vol, apr_psi,
               may_vol, may_psi, jun_vol, jun_psi, jul_vol, jul_psi, aug_vol, aug_psi,
               sep_vol, sep_psi, oct_vol, oct_psi, nov_vol, nov_psi, dec_vol, dec_psi
        FROM stg_inj_modern
        WHERE api IS NOT NULL
          AND LEFT(report_year, 4) BETWEEN '2011' AND '2023'
          AND UPPER(COALESCE(TRIM(fluid_type), '')) <> 'GAS'
    ) d
    CROSS JOIN (
        SELECT 1 AS mon UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4
        UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8
        UNION ALL SELECT 9 UNION ALL SELECT 10 UNION ALL SELECT 11 UNION ALL SELECT 12
    ) m
) x
WHERE x.vol > 0;

INSERT INTO T_InjectionMonthly (WellID, OperatorID, ReportMonth, VolumeBarrels, PressurePSI)
WITH ranked AS (
    SELECT l.*,
           SUM(vol) OVER (PARTITION BY api, report_month)                       AS total_vol,
           MAX(psi) OVER (PARTITION BY api, report_month)                       AS max_psi,
           ROW_NUMBER() OVER (PARTITION BY api, report_month ORDER BY vol DESC) AS rn
    FROM stg_inj_long l
)
SELECT w.WellID,
       o.OperatorID,
       r.report_month,
       ROUND(r.total_vol),
       CASE WHEN r.max_psi BETWEEN 0 AND 10000 THEN ROUND(r.max_psi) END
FROM ranked r
JOIN T_Well w     ON w.API_Number   = r.api
JOIN T_Operator o ON o.OperatorName = r.operator_name
WHERE r.rn = 1;
-- Expected: 1,169,208 rows

-- ============================================================
-- 7. T_InjectionAnnual (2006-2010)
--    Multiple reports per well-year (e.g. separate zones) are summed.
--    Gas ('G') excluded for unit consistency.
-- ============================================================
INSERT INTO T_InjectionAnnual (WellID, ReportYear, VolumeBarrels)
SELECT w.WellID,
       CAST(l.report_year AS UNSIGNED),
       ROUND(SUM(CAST(l.total_volume AS DOUBLE)))
FROM stg_inj_legacy l
JOIN T_Well w
  ON w.API_Number = CONCAT('35', LPAD(TRIM(l.api_county), 3, '0'), LPAD(TRIM(l.api_number), 5, '0'))
WHERE l.report_year BETWEEN '2006' AND '2010'
  AND COALESCE(TRIM(l.fluid_type), '') <> 'G'
GROUP BY w.WellID, l.report_year
HAVING SUM(CAST(l.total_volume AS DOUBLE)) > 0;
-- Expected: 40,486 rows

-- ============================================================
-- 8. T_Earthquake (2006-2023)
--    a) Oklahoma only (drops Kansas, Texas, Arkansas, New Mexico events;
--       rows without a state are kept only if inside Oklahoma's bounds)
--    b) 2018 file stitches two catalogs; drop old-system rows that match a
--       new-system event within 60 seconds and 0.1 degrees (16 duplicates)
--    c) Fix truncated/variant county names
-- ============================================================
-- Index speeds up the duplicate check (run once; skip if it already exists)
CREATE INDEX idx_eq_source ON stg_earthquakes (source_file);

INSERT INTO T_Earthquake (SourceEventID, OriginTime, Latitude, Longitude,
                          DepthKm, Magnitude, CountyID, CatalogFormat)
SELECT e.event_id,
       CAST(e.origin_time AS DATETIME(2)),
       CAST(e.latitude AS DOUBLE),
       CAST(e.longitude AS DOUBLE),
       CAST(e.depth_km AS DOUBLE),
       CAST(e.magnitude AS DOUBLE),
       c.CountyID,
       e.catalog_format
FROM stg_earthquakes e
LEFT JOIN T_County c
  ON c.CountyName = CASE UPPER(TRIM(e.county))
                        WHEN 'LEFLORE' THEN 'LE FLORE'
                        WHEN 'LE'      THEN 'LE FLORE'
                        WHEN 'ROGER'   THEN 'ROGER MILLS'
                        ELSE UPPER(TRIM(e.county))
                    END
WHERE
    (e.state = 'Oklahoma'
     OR (e.state IS NULL
         AND CAST(e.latitude AS DOUBLE)  >= 33.5   AND CAST(e.latitude AS DOUBLE)  < 37.0
         AND CAST(e.longitude AS DOUBLE) >= -103.1 AND CAST(e.longitude AS DOUBLE) < -94.3))
    AND NOT (e.source_file = '2018.csv'
             AND e.event_id IS NULL
             AND EXISTS (
                 SELECT 1
                 FROM stg_earthquakes n
                 WHERE n.source_file = '2018.csv'
                   AND n.event_id IS NOT NULL
                   AND ABS(TIMESTAMPDIFF(SECOND, CAST(n.origin_time AS DATETIME),
                                                 CAST(e.origin_time AS DATETIME))) <= 60
                   AND ABS(CAST(n.latitude AS DOUBLE)  - CAST(e.latitude AS DOUBLE))  < 0.1
                   AND ABS(CAST(n.longitude AS DOUBLE) - CAST(e.longitude AS DOUBLE)) < 0.1));
-- Expected: 49,571 rows

UPDATE T_Earthquake q
JOIN T_Region r
  ON  q.Latitude  >= r.MinLatitude  AND q.Latitude  < r.MaxLatitude
  AND q.Longitude >= r.MinLongitude AND q.Longitude < r.MaxLongitude
SET q.RegionID = r.RegionID;

-- ============================================================
-- Final row counts
-- ============================================================
SELECT 'T_County' AS table_name, COUNT(*) AS row_count FROM T_County
UNION ALL SELECT 'T_Region',           COUNT(*) FROM T_Region
UNION ALL SELECT 'T_WellType',         COUNT(*) FROM T_WellType
UNION ALL SELECT 'T_Operator',         COUNT(*) FROM T_Operator
UNION ALL SELECT 'T_Well',             COUNT(*) FROM T_Well
UNION ALL SELECT 'T_InjectionAnnual',  COUNT(*) FROM T_InjectionAnnual
UNION ALL SELECT 'T_InjectionMonthly', COUNT(*) FROM T_InjectionMonthly
UNION ALL SELECT 'T_Earthquake',       COUNT(*) FROM T_Earthquake;
