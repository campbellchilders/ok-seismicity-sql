-- ============================================================
-- 02_staging_tables.sql
-- Raw "landing" tables. Every column is text so nothing is rejected
-- on load; types are converted later in 04_load_and_clean.sql.
--
-- Before running: run scripts/prepare_data.py, then copy the three
-- CSVs from output/ into MySQL's secure_file_priv folder.
-- Update the paths below if your folder differs.
-- ============================================================

USE ok_seismicity;

-- ------------------------------------------------------------
-- Injection volumes, 2011-2025 (monthly format, 56 source columns)
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS stg_inj_modern (
    api                    VARCHAR(30),
    operator_name          VARCHAR(255),
    well_name              VARCHAR(255),
    well_number            VARCHAR(50),
    status                 VARCHAR(30),
    well_status            VARCHAR(30),
    well_type              VARCHAR(30),
    lat                    VARCHAR(30),
    lon                    VARCHAR(30),
    county                 VARCHAR(50),
    section_no             VARCHAR(10),     -- "Section" in source
    township               VARCHAR(10),
    twp_range              VARCHAR(10),     -- "Range" in source (reserved word)
    qtr4                   VARCHAR(10),
    qtr3                   VARCHAR(10),
    qtr2                   VARCHAR(10),
    qtr1                   VARCHAR(10),
    pm                     VARCHAR(10),
    total_depth            VARCHAR(20),
    plug_back_total_depth  VARCHAR(20),
    permit_formation_name  VARCHAR(1000),   -- longest value is 382 characters
    inj_top_depth          VARCHAR(20),
    inj_bot_depth          VARCHAR(20),
    last_mit_date          VARCHAR(40),
    commission_order_no    VARCHAR(30),
    report_year            VARCHAR(40),
    measurement_type       VARCHAR(30),
    modify_date            VARCHAR(40),
    fluid_type             VARCHAR(30),
    prod_report_type       VARCHAR(30),
    packer                 VARCHAR(10),
    packer_depth           VARCHAR(20),
    jan_vol VARCHAR(30), jan_psi VARCHAR(30),
    feb_vol VARCHAR(30), feb_psi VARCHAR(30),
    mar_vol VARCHAR(30), mar_psi VARCHAR(30),
    apr_vol VARCHAR(30), apr_psi VARCHAR(30),
    may_vol VARCHAR(30), may_psi VARCHAR(30),
    jun_vol VARCHAR(30), jun_psi VARCHAR(30),
    jul_vol VARCHAR(30), jul_psi VARCHAR(30),
    aug_vol VARCHAR(30), aug_psi VARCHAR(30),
    sep_vol VARCHAR(30), sep_psi VARCHAR(30),
    oct_vol VARCHAR(30), oct_psi VARCHAR(30),
    nov_vol VARCHAR(30), nov_psi VARCHAR(30),
    dec_vol VARCHAR(30), dec_psi VARCHAR(30),
    source_file            VARCHAR(100)
);

TRUNCATE TABLE stg_inj_modern;

LOAD DATA INFILE 'C:/ProgramData/MySQL/MySQL Server 8.4/Uploads/uic_injection_2011_2025.csv'
INTO TABLE stg_inj_modern
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n';
-- Expected: 167,937 rows

-- ------------------------------------------------------------
-- Injection volumes, 2006-2010 (yearly format, 10 source columns)
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS stg_inj_legacy (
    api_county     VARCHAR(10),
    api_number     VARCHAR(20),
    lease_name     VARCHAR(255),
    well_number    VARCHAR(50),
    latitude       VARCHAR(30),
    longitude      VARCHAR(30),
    report_year    VARCHAR(10),
    fluid_type     VARCHAR(10),
    packer_depth   VARCHAR(20),
    total_volume   VARCHAR(30),
    source_file    VARCHAR(100)
);

TRUNCATE TABLE stg_inj_legacy;

LOAD DATA INFILE 'C:/ProgramData/MySQL/MySQL Server 8.4/Uploads/uic_injection_2006_2010.csv'
INTO TABLE stg_inj_legacy
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n';
-- Expected: 53,409 rows

-- ------------------------------------------------------------
-- Earthquake catalog, 2006-2023 (two OGS layouts, standardized)
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS stg_earthquakes (
    event_id          VARCHAR(20),
    origin_time       VARCHAR(40),
    latitude          VARCHAR(20),
    longitude         VARCHAR(20),
    depth_km          VARCHAR(20),
    magnitude         VARCHAR(10),
    magnitude_type    VARCHAR(20),
    magnitude_source  VARCHAR(20),
    max_mmi           VARCHAR(10),
    county            VARCHAR(50),
    state             VARCHAR(30),
    status            VARCHAR(30),
    catalog_format    VARCHAR(20),
    source_file       VARCHAR(20)
);

TRUNCATE TABLE stg_earthquakes;

LOAD DATA INFILE 'C:/ProgramData/MySQL/MySQL Server 8.4/Uploads/ok_earthquakes_2006_2023.csv'
INTO TABLE stg_earthquakes
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n';
-- Expected: 50,585 rows

-- Row-count check by source file
SELECT source_file, COUNT(*) AS row_count FROM stg_inj_modern  GROUP BY source_file
UNION ALL
SELECT source_file, COUNT(*)              FROM stg_inj_legacy  GROUP BY source_file
UNION ALL
SELECT source_file, COUNT(*)              FROM stg_earthquakes GROUP BY source_file;
