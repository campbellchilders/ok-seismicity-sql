-- ============================================================
-- 03_final_tables.sql
-- Normalized schema: 4 reference tables + 4 main tables.
-- Every table uses a single-column surrogate primary key.
-- Safe to rerun (drops final tables only, never staging tables).
-- ============================================================

USE ok_seismicity;

DROP TABLE IF EXISTS T_InjectionMonthly;
DROP TABLE IF EXISTS T_InjectionAnnual;
DROP TABLE IF EXISTS T_Earthquake;
DROP TABLE IF EXISTS T_Well;
DROP TABLE IF EXISTS T_Operator;
DROP TABLE IF EXISTS T_WellType;
DROP TABLE IF EXISTS T_Region;
DROP TABLE IF EXISTS T_County;

-- ===================== Reference tables =====================

-- Oklahoma's 77 counties; CountyCode = the 3-digit county code used in API well numbers
CREATE TABLE T_County (
    CountyID     INT AUTO_INCREMENT PRIMARY KEY,
    CountyCode   CHAR(3)      NOT NULL UNIQUE,
    CountyName   VARCHAR(50)  NOT NULL UNIQUE
);

-- 3x3 latitude/longitude grid over Oklahoma (replaces GIS mapping)
CREATE TABLE T_Region (
    RegionID      INT AUTO_INCREMENT PRIMARY KEY,
    RegionName    VARCHAR(50)   NOT NULL UNIQUE,
    MinLatitude   DECIMAL(9,6)  NOT NULL,
    MaxLatitude   DECIMAL(9,6)  NOT NULL,
    MinLongitude  DECIMAL(10,6) NOT NULL,
    MaxLongitude  DECIMAL(10,6) NOT NULL
);

-- OCC well type codes; IsDisposal flags Class II disposal wells
CREATE TABLE T_WellType (
    WellTypeID    INT AUTO_INCREMENT PRIMARY KEY,
    WellTypeCode  VARCHAR(10)  NOT NULL UNIQUE,
    WellTypeDesc  VARCHAR(100),
    IsDisposal    BOOLEAN      NOT NULL DEFAULT FALSE
);

CREATE TABLE T_Operator (
    OperatorID    INT AUTO_INCREMENT PRIMARY KEY,
    OperatorName  VARCHAR(255) NOT NULL UNIQUE
);

-- ======================= Main tables ========================

CREATE TABLE T_Well (
    WellID         INT AUTO_INCREMENT PRIMARY KEY,
    API_Number     CHAR(10)      NOT NULL UNIQUE,
    WellName       VARCHAR(255),
    WellNumber     VARCHAR(50),
    CountyID       INT           NOT NULL,
    RegionID       INT           NULL,
    WellTypeID     INT           NULL,       -- NULL for wells seen only in 2006-2010
    Latitude       DECIMAL(9,6),
    Longitude      DECIMAL(10,6),
    FormationName  VARCHAR(1000),
    IsArbuckle     BOOLEAN       NOT NULL DEFAULT FALSE,
    CONSTRAINT FK_Well_County   FOREIGN KEY (CountyID)   REFERENCES T_County (CountyID)     ON DELETE RESTRICT,
    CONSTRAINT FK_Well_Region   FOREIGN KEY (RegionID)   REFERENCES T_Region (RegionID)     ON DELETE RESTRICT,
    CONSTRAINT FK_Well_WellType FOREIGN KEY (WellTypeID) REFERENCES T_WellType (WellTypeID) ON DELETE RESTRICT
);

-- 2011-2023: one row per well per month (operator stored here because wells change owners)
CREATE TABLE T_InjectionMonthly (
    InjectionMonthlyID  INT AUTO_INCREMENT PRIMARY KEY,
    WellID              INT     NOT NULL,
    OperatorID          INT     NOT NULL,
    ReportMonth         DATE    NOT NULL,
    VolumeBarrels       BIGINT  NOT NULL DEFAULT 0,
    PressurePSI         INT,
    CONSTRAINT UQ_InjMonthly_WellMonth UNIQUE (WellID, ReportMonth),
    CONSTRAINT FK_InjMonthly_Well     FOREIGN KEY (WellID)     REFERENCES T_Well (WellID)         ON DELETE RESTRICT,
    CONSTRAINT FK_InjMonthly_Operator FOREIGN KEY (OperatorID) REFERENCES T_Operator (OperatorID) ON DELETE RESTRICT
);

-- 2006-2010: one row per well per year (source only reports yearly totals)
CREATE TABLE T_InjectionAnnual (
    InjectionAnnualID  INT AUTO_INCREMENT PRIMARY KEY,
    WellID             INT       NOT NULL,
    ReportYear         SMALLINT  NOT NULL,
    VolumeBarrels      BIGINT    NOT NULL DEFAULT 0,
    CONSTRAINT UQ_InjAnnual_WellYear UNIQUE (WellID, ReportYear),
    CONSTRAINT FK_InjAnnual_Well FOREIGN KEY (WellID) REFERENCES T_Well (WellID) ON DELETE RESTRICT
);

CREATE TABLE T_Earthquake (
    EarthquakeID    INT AUTO_INCREMENT PRIMARY KEY,
    SourceEventID   VARCHAR(20),
    OriginTime      DATETIME(2)    NOT NULL,
    Latitude        DECIMAL(9,6)   NOT NULL,
    Longitude       DECIMAL(10,6)  NOT NULL,
    DepthKm         DECIMAL(6,3),
    Magnitude       DECIMAL(3,1),
    CountyID        INT            NULL,
    RegionID        INT            NULL,
    CatalogFormat   VARCHAR(10)    NOT NULL,
    CONSTRAINT FK_Earthquake_County FOREIGN KEY (CountyID) REFERENCES T_County (CountyID) ON DELETE RESTRICT,
    CONSTRAINT FK_Earthquake_Region FOREIGN KEY (RegionID) REFERENCES T_Region (RegionID) ON DELETE RESTRICT
);

SHOW TABLES;
