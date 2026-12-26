-- ============================================================
-- 05_analysis.sql
-- Analysis queries and dashboard views.
-- Run each query on its own (highlight it, then run).
-- "M3.0+" = magnitude 3.0 or greater. A magnitude cutoff is used because
-- sensor coverage improved over time, so small-quake counts are not comparable.
-- ============================================================

USE ok_seismicity;

-- ============================================================
-- Helper view: one row per well per year (2006-2023)
-- Combines yearly (2006-2010) and monthly (2011-2023) injection data
-- ============================================================
CREATE OR REPLACE VIEW V_WellYearInjection AS
SELECT WellID, ReportYear, VolumeBarrels
FROM T_InjectionAnnual
UNION ALL
SELECT WellID, YEAR(ReportMonth) AS ReportYear, SUM(VolumeBarrels) AS VolumeBarrels
FROM T_InjectionMonthly
GROUP BY WellID, YEAR(ReportMonth);


-- ============================================================
-- Query 1: Yearly injection vs. M3.0+ earthquakes (2006-2023)
-- Question: Did earthquakes rise and fall with Arbuckle disposal?
-- Finding:  Arbuckle disposal rose 8x (80M bbl in 2006 to 646M in 2014)
--           and fell 62% to 247M by 2023. M3.0+ earthquakes peaked in
--           2015 (901), one year after the injection peak, then fell
--           98% to 18 in 2023. Non-Arbuckle disposal stayed fairly flat.
-- ============================================================
WITH inj AS (
    SELECT v.ReportYear AS yr,
           SUM(v.VolumeBarrels) AS total_bbl,
           SUM(CASE WHEN wt.IsDisposal THEN v.VolumeBarrels ELSE 0 END) AS disposal_bbl,
           SUM(CASE WHEN wt.IsDisposal AND w.IsArbuckle THEN v.VolumeBarrels ELSE 0 END) AS arb_disposal_bbl
    FROM V_WellYearInjection v
    JOIN T_Well w           ON w.WellID = v.WellID
    LEFT JOIN T_WellType wt ON wt.WellTypeID = w.WellTypeID
    GROUP BY v.ReportYear
),
eq AS (
    SELECT YEAR(OriginTime) AS yr,
           SUM(Magnitude >= 3.0) AS m30_quakes
    FROM T_Earthquake
    GROUP BY YEAR(OriginTime)
)
SELECT inj.yr                               AS report_year,
       ROUND(inj.total_bbl / 1e6)           AS total_million_bbl,
       ROUND(inj.disposal_bbl / 1e6)        AS disposal_million_bbl,
       ROUND(inj.arb_disposal_bbl / 1e6)    AS arbuckle_disposal_million_bbl,
       eq.m30_quakes                        AS m3_plus_quakes
FROM inj
LEFT JOIN eq ON eq.yr = inj.yr
ORDER BY inj.yr;


-- ============================================================
-- Query 2: Monthly lag between Arbuckle disposal and earthquakes
-- Question: How many months after injection changes do M3.0+
--           earthquakes respond? (2011-2023, monthly data)
-- Method:   Correlate monthly quake counts with disposal volume
--           from 0-24 months earlier; highest correlation = best lag.
--           MySQL has no CORR() function, so Pearson's r is computed
--           from its formula.
-- Finding:  Correlation is strong at lag 0 (0.77), peaks at 6-13 months
--           (max 0.87 at 8 and 11 months), then fades to 0.51 at 24 months.
--           M3.0+ earthquake activity tracked Arbuckle disposal most closely
--           ~6-12 months later. Caveat: both series share a long-term trend,
--           which inflates correlation; this shows timing, not proof of cause.
-- ============================================================
WITH RECURSIVE
lags AS (
    SELECT 0 AS lag_months
    UNION ALL
    SELECT lag_months + 1 FROM lags WHERE lag_months < 24
),
months AS (
    SELECT DATE('2011-01-01') AS month_start
    UNION ALL
    SELECT month_start + INTERVAL 1 MONTH FROM months WHERE month_start < '2023-12-01'
),
inj AS (
    SELECT im.ReportMonth AS month_start,
           SUM(im.VolumeBarrels) / 1e6 AS million_bbl
    FROM T_InjectionMonthly im
    JOIN T_Well w      ON w.WellID = im.WellID
    JOIN T_WellType wt ON wt.WellTypeID = w.WellTypeID
    WHERE wt.IsDisposal AND w.IsArbuckle
    GROUP BY im.ReportMonth
),
quakes AS (
    SELECT mo.month_start,
           COUNT(q.EarthquakeID) AS m30_quakes
    FROM months mo
    LEFT JOIN T_Earthquake q
           ON q.Magnitude >= 3.0
          AND q.OriginTime >= mo.month_start
          AND q.OriginTime <  mo.month_start + INTERVAL 1 MONTH
    GROUP BY mo.month_start
),
pairs AS (
    SELECT l.lag_months,
           i.million_bbl AS x,
           qk.m30_quakes AS y
    FROM lags l
    JOIN quakes qk
    JOIN inj i ON i.month_start = qk.month_start - INTERVAL l.lag_months MONTH
)
SELECT lag_months,
       COUNT(*) AS months_compared,
       ROUND( (COUNT(*) * SUM(x * y) - SUM(x) * SUM(y))
            / SQRT( (COUNT(*) * SUM(x * x) - SUM(x) * SUM(x))
                  * (COUNT(*) * SUM(y * y) - SUM(y) * SUM(y)) ), 3) AS correlation
FROM pairs
GROUP BY lag_months
ORDER BY lag_months;


-- ============================================================
-- Query 3: Arbuckle disposal vs. M3.0+ earthquakes by region
-- Question: Did earthquakes cluster in the regions with the most
--           Arbuckle disposal? (2006-2023)
-- Finding:  Earthquakes clustered where Arbuckle disposal was heaviest.
--           North-Central: 54.3% of disposal and 54.1% of M3.0+ quakes.
--           Top 3 regions (North-Central, Central, Northwest) = 86% of
--           disposal and 97% of quakes. Exceptions: Central had more quakes
--           than its disposal share (31% vs 19%); East-Central had fewer
--           (0.9% vs 6.4%), suggesting local geology also matters.
-- ============================================================
WITH inj AS (
    SELECT w.RegionID,
           SUM(v.VolumeBarrels) AS arb_bbl
    FROM V_WellYearInjection v
    JOIN T_Well w      ON w.WellID = v.WellID
    JOIN T_WellType wt ON wt.WellTypeID = w.WellTypeID
    WHERE wt.IsDisposal AND w.IsArbuckle AND w.RegionID IS NOT NULL
    GROUP BY w.RegionID
),
eq AS (
    SELECT RegionID,
           COUNT(*) AS m30_quakes
    FROM T_Earthquake
    WHERE Magnitude >= 3.0 AND RegionID IS NOT NULL
    GROUP BY RegionID
)
SELECT r.RegionName,
       ROUND(COALESCE(inj.arb_bbl, 0) / 1e6)                                              AS arbuckle_disposal_million_bbl,
       ROUND(100 * COALESCE(inj.arb_bbl, 0) / SUM(COALESCE(inj.arb_bbl, 0)) OVER (), 1)    AS pct_of_disposal,
       COALESCE(eq.m30_quakes, 0)                                                         AS m3_plus_quakes,
       ROUND(100 * COALESCE(eq.m30_quakes, 0) / SUM(COALESCE(eq.m30_quakes, 0)) OVER (), 1) AS pct_of_quakes
FROM T_Region r
LEFT JOIN inj ON inj.RegionID = r.RegionID
LEFT JOIN eq  ON eq.RegionID  = r.RegionID
ORDER BY arbuckle_disposal_million_bbl DESC;


-- ============================================================
-- Query 4: Peak vs. recent, Arbuckle disposal and quakes by region
-- Question: How much did each region reduce Arbuckle disposal after
--           the peak, and how much did earthquakes decline?
-- Periods:  Peak = 2014-2015 avg/yr; Recent = 2021-2023 avg/yr
-- Finding:  Statewide, Arbuckle disposal fell ~59% from the 2014-15 peak
--           to 2021-23, while M3.0+ quakes fell ~97%. North-Central cut
--           68% and quakes fell from 481/yr to 7/yr (-99%). Central cut
--           only 34% yet quakes fell 97%, suggesting it was also affected
--           by disposal in neighboring North-Central. East-Central's
--           +200% is 1/yr to 3/yr: too small to be meaningful.
-- ============================================================
WITH inj AS (
    SELECT w.RegionID,
           SUM(CASE WHEN v.ReportYear IN (2014, 2015)       THEN v.VolumeBarrels ELSE 0 END) / 2 AS peak_bbl,
           SUM(CASE WHEN v.ReportYear BETWEEN 2021 AND 2023 THEN v.VolumeBarrels ELSE 0 END) / 3 AS recent_bbl
    FROM V_WellYearInjection v
    JOIN T_Well w      ON w.WellID = v.WellID
    JOIN T_WellType wt ON wt.WellTypeID = w.WellTypeID
    WHERE wt.IsDisposal AND w.IsArbuckle
    GROUP BY w.RegionID
),
eq AS (
    SELECT RegionID,
           SUM(YEAR(OriginTime) IN (2014, 2015)) / 2       AS peak_q,
           SUM(YEAR(OriginTime) BETWEEN 2021 AND 2023) / 3 AS recent_q
    FROM T_Earthquake
    WHERE Magnitude >= 3.0
    GROUP BY RegionID
)
SELECT r.RegionName,
       ROUND(COALESCE(inj.peak_bbl, 0) / 1e6, 1)                              AS peak_disposal_mbbl_yr,
       ROUND(COALESCE(inj.recent_bbl, 0) / 1e6, 1)                            AS recent_disposal_mbbl_yr,
       ROUND(100 * (inj.recent_bbl - inj.peak_bbl) / NULLIF(inj.peak_bbl, 0)) AS disposal_pct_change,
       ROUND(COALESCE(eq.peak_q, 0), 1)                                       AS peak_quakes_yr,
       ROUND(COALESCE(eq.recent_q, 0), 1)                                     AS recent_quakes_yr,
       ROUND(100 * (eq.recent_q - eq.peak_q) / NULLIF(eq.peak_q, 0))          AS quake_pct_change
FROM T_Region r
LEFT JOIN inj ON inj.RegionID = r.RegionID
LEFT JOIN eq  ON eq.RegionID  = r.RegionID
ORDER BY peak_disposal_mbbl_yr DESC;


-- ============================================================
-- Query 5: Active Arbuckle disposal wells and volume per well
-- Question: Did disposal fall because fewer wells operated, or
--           because each well injected less? (2011-2023)
-- Finding:  Active Arbuckle disposal wells peaked at 426 (2014) and fell
--           only 15% to 363 by 2023, while average volume per well fell
--           55% (1.52M bbl/yr to 681K). The reduction came mostly from
--           lower injection per well, not from shutting wells in.
-- ============================================================
WITH well_year AS (
    SELECT im.WellID,
           YEAR(im.ReportMonth) AS yr,
           SUM(im.VolumeBarrels) AS bbl
    FROM T_InjectionMonthly im
    JOIN T_Well w      ON w.WellID = im.WellID
    JOIN T_WellType wt ON wt.WellTypeID = w.WellTypeID
    WHERE wt.IsDisposal AND w.IsArbuckle
    GROUP BY im.WellID, YEAR(im.ReportMonth)
),
yearly AS (
    SELECT yr,
           COUNT(*)  AS active_wells,
           SUM(bbl)  AS total_bbl,
           AVG(bbl)  AS avg_bbl_per_well
    FROM well_year
    GROUP BY yr
)
SELECT yr                                                         AS report_year,
       active_wells,
       ROUND(100 * (active_wells - LAG(active_wells) OVER (ORDER BY yr))
                 / LAG(active_wells) OVER (ORDER BY yr), 1)       AS wells_pct_change,
       ROUND(total_bbl / 1e6)                                     AS total_million_bbl,
       ROUND(avg_bbl_per_well / 1e3)                              AS avg_thousand_bbl_per_well
FROM yearly
ORDER BY yr;


-- ============================================================
-- Query 6: Commercial vs. non-commercial disposal by year
-- Question: How did the mix of disposal shift between operators
--           disposing of their own water (non-commercial) and
--           third-party disposal companies (commercial)? (2006-2023)
-- Note:     2015 commercial volume is understated: most commercial
--           wells are missing from the OCC 2015 file (62 vs ~270).
-- Finding:  Commercial (third-party) disposal held ~10-12% of disposal volume
--           from 2006-2016, then tripled to ~30% by 2018 and 33.7% by 2023.
--           Commercial volume roughly doubled (135M to 275M bbl, 2014-2023)
--           while non-commercial fell by half (1,111M to 540M). Caveat: the
--           shift coincides with a 2015-16 reporting form change, which may
--           account for part of it.
-- ============================================================
SELECT v.ReportYear                                                                                AS report_year,
       ROUND(SUM(CASE WHEN wt.WellTypeCode = '2DCM' THEN v.VolumeBarrels ELSE 0 END) / 1e6)         AS commercial_mbbl,
       ROUND(SUM(CASE WHEN wt.WellTypeCode = '2DNC' THEN v.VolumeBarrels ELSE 0 END) / 1e6)         AS noncommercial_mbbl,
       ROUND(SUM(CASE WHEN wt.WellTypeCode IN ('2D', 'SWD') THEN v.VolumeBarrels ELSE 0 END) / 1e6) AS other_disposal_mbbl,
       ROUND(100 * SUM(CASE WHEN wt.WellTypeCode = '2DCM' THEN v.VolumeBarrels ELSE 0 END)
                 / SUM(v.VolumeBarrels), 1)                                                        AS commercial_pct
FROM V_WellYearInjection v
JOIN T_Well w      ON w.WellID = v.WellID
JOIN T_WellType wt ON wt.WellTypeID = w.WellTypeID
WHERE wt.IsDisposal
GROUP BY v.ReportYear
ORDER BY v.ReportYear;


-- ============================================================
-- Query 7: Earthquake magnitude mix by year
-- Question: Did the size of earthquakes change, not just the count?
-- Finding:  Larger earthquakes declined along with the total count. M4.0+
--           peaked at 27 in 2015 and has been 1-2/yr since 2019. Largest
--           events: M5.7 (2011) and M5.8 (2016). Recent years still see a
--           largest event of ~M4.0-4.5, so activity is reduced, not eliminated.
-- ============================================================
SELECT YEAR(OriginTime)                              AS quake_year,
       SUM(Magnitude >= 2.5 AND Magnitude < 3.0)     AS m25_to_29,
       SUM(Magnitude >= 3.0 AND Magnitude < 4.0)     AS m30_to_39,
       SUM(Magnitude >= 4.0)                         AS m40_plus,
       MAX(Magnitude)                                AS largest_quake
FROM T_Earthquake
GROUP BY YEAR(OriginTime)
ORDER BY quake_year;


-- ============================================================
-- Dashboard views (Power BI connects to these)
-- ============================================================

-- Yearly totals: injection by category + earthquakes by size
CREATE OR REPLACE VIEW V_YearlySummary AS
WITH inj AS (
    SELECT v.ReportYear AS yr,
           SUM(v.VolumeBarrels) AS total_bbl,
           SUM(CASE WHEN wt.IsDisposal THEN v.VolumeBarrels ELSE 0 END) AS disposal_bbl,
           SUM(CASE WHEN wt.IsDisposal AND w.IsArbuckle THEN v.VolumeBarrels ELSE 0 END) AS arb_disposal_bbl
    FROM V_WellYearInjection v
    JOIN T_Well w           ON w.WellID = v.WellID
    LEFT JOIN T_WellType wt ON wt.WellTypeID = w.WellTypeID
    GROUP BY v.ReportYear
),
eq AS (
    SELECT YEAR(OriginTime) AS yr,
           SUM(Magnitude >= 2.5) AS m25_quakes,
           SUM(Magnitude >= 3.0) AS m30_quakes,
           SUM(Magnitude >= 4.0) AS m40_quakes,
           MAX(Magnitude)        AS largest_quake
    FROM T_Earthquake
    GROUP BY YEAR(OriginTime)
)
SELECT inj.yr                               AS ReportYear,
       ROUND(inj.total_bbl / 1e6, 1)        AS TotalInjection_MBbl,
       ROUND(inj.disposal_bbl / 1e6, 1)     AS Disposal_MBbl,
       ROUND(inj.arb_disposal_bbl / 1e6, 1) AS ArbuckleDisposal_MBbl,
       eq.m25_quakes                        AS Quakes_M25Plus,
       eq.m30_quakes                        AS Quakes_M30Plus,
       eq.m40_quakes                        AS Quakes_M40Plus,
       eq.largest_quake                     AS LargestQuake
FROM inj
LEFT JOIN eq ON eq.yr = inj.yr;

-- Monthly Arbuckle disposal vs. M3.0+ quakes (2011-2023)
CREATE OR REPLACE VIEW V_MonthlyTrend AS
WITH inj AS (
    SELECT im.ReportMonth AS month_start,
           SUM(im.VolumeBarrels) AS arb_bbl
    FROM T_InjectionMonthly im
    JOIN T_Well w      ON w.WellID = im.WellID
    JOIN T_WellType wt ON wt.WellTypeID = w.WellTypeID
    WHERE wt.IsDisposal AND w.IsArbuckle
    GROUP BY im.ReportMonth
),
eq AS (
    SELECT DATE_FORMAT(OriginTime, '%Y-%m-01') AS month_start,
           COUNT(*) AS m30_quakes
    FROM T_Earthquake
    WHERE Magnitude >= 3.0
    GROUP BY DATE_FORMAT(OriginTime, '%Y-%m-01')
)
SELECT inj.month_start             AS MonthStart,
       ROUND(inj.arb_bbl / 1e6, 2) AS ArbuckleDisposal_MBbl,
       COALESCE(eq.m30_quakes, 0)  AS Quakes_M30Plus
FROM inj
LEFT JOIN eq ON eq.month_start = inj.month_start;

-- Region x year: Arbuckle disposal and M3.0+ quakes
CREATE OR REPLACE VIEW V_RegionYear AS
WITH years AS (
    SELECT DISTINCT ReportYear AS yr FROM V_WellYearInjection
),
inj AS (
    SELECT w.RegionID, v.ReportYear AS yr, SUM(v.VolumeBarrels) AS arb_bbl
    FROM V_WellYearInjection v
    JOIN T_Well w      ON w.WellID = v.WellID
    JOIN T_WellType wt ON wt.WellTypeID = w.WellTypeID
    WHERE wt.IsDisposal AND w.IsArbuckle AND w.RegionID IS NOT NULL
    GROUP BY w.RegionID, v.ReportYear
),
eq AS (
    SELECT RegionID, YEAR(OriginTime) AS yr, COUNT(*) AS m30_quakes
    FROM T_Earthquake
    WHERE Magnitude >= 3.0 AND RegionID IS NOT NULL
    GROUP BY RegionID, YEAR(OriginTime)
)
SELECT r.RegionName,
       y.yr                                     AS ReportYear,
       ROUND(COALESCE(inj.arb_bbl, 0) / 1e6, 1) AS ArbuckleDisposal_MBbl,
       COALESCE(eq.m30_quakes, 0)               AS Quakes_M30Plus
FROM T_Region r
CROSS JOIN years y
LEFT JOIN inj ON inj.RegionID = r.RegionID AND inj.yr = y.yr
LEFT JOIN eq  ON eq.RegionID  = r.RegionID AND eq.yr  = y.yr;

-- Commercial vs. non-commercial disposal by year
CREATE OR REPLACE VIEW V_DisposalMix AS
SELECT v.ReportYear,
       ROUND(SUM(CASE WHEN wt.WellTypeCode = '2DCM' THEN v.VolumeBarrels ELSE 0 END) / 1e6, 1)         AS Commercial_MBbl,
       ROUND(SUM(CASE WHEN wt.WellTypeCode = '2DNC' THEN v.VolumeBarrels ELSE 0 END) / 1e6, 1)         AS NonCommercial_MBbl,
       ROUND(SUM(CASE WHEN wt.WellTypeCode IN ('2D', 'SWD') THEN v.VolumeBarrels ELSE 0 END) / 1e6, 1) AS OtherDisposal_MBbl
FROM V_WellYearInjection v
JOIN T_Well w      ON w.WellID = v.WellID
JOIN T_WellType wt ON wt.WellTypeID = w.WellTypeID
WHERE wt.IsDisposal
GROUP BY v.ReportYear;
