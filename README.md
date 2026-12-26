# Oklahoma Wastewater Disposal & Seismic Activity Analysis (SQL)

A MySQL database and analysis of 18 years of Oklahoma injection well data and earthquake records (2006–2023), with a Power BI dashboard built on SQL views.

**Question:** How did wastewater disposal volumes change across Oklahoma from 2006 to 2023, and how did seismic activity change alongside them, especially after the 2015–2016 regulatory changes to disposal in the Arbuckle formation?

**Tools:** MySQL 8.4 · MySQL Workbench · Power BI · Python (pandas, for file conversion only)

![Dashboard](images/dashboard.png)

---

## Key findings

| | Peak | 2023 | Change |
|---|---|---|---|
| Arbuckle disposal (million barrels/yr) | 646 (2014) | 247 | **-62%** |
| M3.0+ earthquakes per year | 901 (2015) | 18 | **-98%** |
| Active Arbuckle disposal wells | 426 (2014) | 363 | -15% |
| Average volume per Arbuckle disposal well (thousand bbl/yr) | 1,516 (2014) | 681 | **-55%** |

1. **Earthquakes rose and fell with Arbuckle disposal.** Arbuckle disposal grew about 8x from 2006 to 2014, and M3.0+ earthquakes peaked the following year. Non-Arbuckle disposal stayed fairly flat over the same period.
2. **Earthquakes followed disposal by about 6–12 months.** Correlating monthly earthquake counts with disposal volumes from 0–24 months earlier, the correlation peaked at 0.87 at lags of 8 and 11 months (0.77 with no lag).
3. **Earthquakes clustered where disposal was heaviest.** North-Central Oklahoma accounted for 54.3% of Arbuckle disposal and 54.1% of M3.0+ earthquakes. The top three regions held 86% of disposal and 97% of earthquakes.
4. **Reductions were followed by sharp declines.** From 2014–15 to 2021–23, North-Central cut Arbuckle disposal 68%, and its M3.0+ earthquakes fell from 481 a year to 7.
5. **Operators reduced volume per well rather than shutting wells in.** Active wells fell only 15%, while average volume per well fell 55%.
6. **The share of third-party (commercial) disposal tripled,** from about 10–12% before 2016 to 33.7% in 2023.

> These results show a strong, consistent relationship in timing and location, not proof of cause on its own. Both series share a long-term trend, which inflates correlation, and the 2015–2016 volume decline also coincided with an oil price downturn that reduced drilling activity.

---

## Data

| Dataset | Source | Years | Raw rows |
|---|---|---|---|
| UIC injection volumes (yearly format) | [Oklahoma Corporation Commission](https://oklahoma.gov/occ/divisions/oil-gas/oil-gas-data.html) | 2006–2010 | 53,409 |
| UIC injection volumes (monthly format) | [Oklahoma Corporation Commission](https://oklahoma.gov/occ/divisions/oil-gas/oil-gas-data.html) | 2011–2025 | 167,937 |
| Earthquake catalog | [Oklahoma Geological Survey](https://www.ou.edu/ogs/research/earthquakes/catalogs) | 2006–2023 | 50,585 |

The analysis covers **2006–2023**, the years both sources share. Raw data files are not included in this repo. Download them from the links above.

---

## Database design

Staging tables hold the raw data as text. Cleaned data is loaded into a normalized schema with single-column surrogate keys. Reference tables: `T_County`, `T_Region`, `T_WellType`, `T_Operator`.

```mermaid
erDiagram
  T_County ||--o{ T_Well : contains
  T_County |o--o{ T_Earthquake : "is location of"
  T_Region |o--o{ T_Well : contains
  T_Region |o--o{ T_Earthquake : contains
  T_WellType |o--o{ T_Well : classifies
  T_Well ||--o{ T_InjectionMonthly : reports
  T_Well ||--o{ T_InjectionAnnual : reports
  T_Operator ||--o{ T_InjectionMonthly : files
  T_County {
    int CountyID PK
    char CountyCode
    varchar CountyName
  }
  T_Region {
    int RegionID PK
    varchar RegionName
    decimal MinLatitude
    decimal MaxLatitude
    decimal MinLongitude
    decimal MaxLongitude
  }
  T_WellType {
    int WellTypeID PK
    varchar WellTypeCode
    varchar WellTypeDesc
    boolean IsDisposal
  }
  T_Operator {
    int OperatorID PK
    varchar OperatorName
  }
  T_Well {
    int WellID PK
    char API_Number
    varchar WellName
    int CountyID FK
    int RegionID FK
    int WellTypeID FK
    decimal Latitude
    decimal Longitude
    varchar FormationName
    boolean IsArbuckle
  }
  T_InjectionMonthly {
    int InjectionMonthlyID PK
    int WellID FK
    int OperatorID FK
    date ReportMonth
    bigint VolumeBarrels
    int PressurePSI
  }
  T_InjectionAnnual {
    int InjectionAnnualID PK
    int WellID FK
    smallint ReportYear
    bigint VolumeBarrels
  }
  T_Earthquake {
    int EarthquakeID PK
    varchar SourceEventID
    datetime OriginTime
    decimal Latitude
    decimal Longitude
    decimal DepthKm
    decimal Magnitude
    int CountyID FK
    int RegionID FK
    varchar CatalogFormat
  }
```

| Table | Rows |
|---|---|
| T_County | 77 |
| T_Region | 9 |
| T_WellType | 22 |
| T_Operator | 2,050 |
| T_Well | 14,817 |
| T_InjectionAnnual (2006–2010) | 40,486 |
| T_InjectionMonthly (2011–2023) | 1,169,208 |
| T_Earthquake | 49,571 |

Regions are a 3×3 latitude/longitude grid over Oklahoma. Points are assigned with Min-inclusive, Max-exclusive ranges, so boundary points land in exactly one region.

---

## Data cleaning

All cleaning is done in SQL (`sql/04_load_and_clean.sql`):

**Injection data**
- Rebuilt 2006–2010 well IDs from split county and well codes into the standard 10-digit API number (`35` + county + well), so both eras join on one key
- Unpivoted 12 monthly volume columns into one row per well per month
- Combined **half-year reports** (Jan–Jun and Jul–Dec filed as separate rows) and mid-year operator changes by summing volumes, rather than deleting rows as duplicates
- Removed ~500 exact double-submissions
- Excluded gas injection, which is reported in cubic feet, not barrels
- Dropped zero and negative volumes; set impossible pressure readings (>10,000 PSI) to NULL; dropped 33 rows with typo years (e.g. 2170)

**Wells**
- One row per well, using each well's most recent record
- County taken from the API code instead of the inconsistent county name column
- Coordinates outside Oklahoma set to NULL; well type codes standardized (e.g. `2RIn` / `2RIN`)

**Earthquakes**
- Two catalog layouts (2006–2017 and 2018+) mapped into one structure
- Kept Oklahoma events only (dropped 998 from neighboring states)
- Removed 16 duplicate events where two catalogs overlap in the 2018 file
- Fixed truncated and variant county names
- Used a **magnitude 3.0+ cutoff** for comparisons, since improved sensor coverage detects many more small earthquakes in later years

---

## Analysis

`sql/05_analysis.sql` contains seven queries, each with its question and finding:

| # | Question | SQL techniques |
|---|---|---|
| 1 | Yearly injection vs. earthquakes | CTEs, conditional aggregation, views |
| 2 | Time lag between disposal and earthquakes | Recursive CTEs, date math, hand-computed Pearson correlation |
| 3 | Disposal vs. earthquakes by region | Window functions (percent of total), LEFT JOIN + COALESCE |
| 4 | Peak vs. recent change by region | Period averages, NULLIF |
| 5 | Active wells vs. volume per well | LAG() for year-over-year change |
| 6 | Commercial vs. non-commercial disposal | Conditional aggregation |
| 7 | Earthquake magnitude mix | Bucketed counts |

It also defines four views (`V_YearlySummary`, `V_MonthlyTrend`, `V_RegionYear`, `V_DisposalMix`) that feed the Power BI dashboard.

---

## Limitations

- **Correlation, not causation.** The analysis shows timing and location patterns; it does not model geology or pressure.
- **2015 commercial disposal is understated.** Most commercial disposal wells are missing from the OCC's 2015 file (62 vs. ~270 in adjacent years), likely due to a reporting form change. The effect on Arbuckle totals is about 4%.
- **2024 excluded.** In the OCC 2024 file, 1,565 records (about 24% of reported volume) have no API number or well attributes.
- **Well type is each well's most recent classification.** Wells converted between types during the period are counted as their latest type.
- **2006–2010 wells not found in later years** (about 1,000) have no well type or formation, so they are excluded from disposal and Arbuckle breakdowns for those years.
- **Operator names are not deduplicated.** The same company may appear under slightly different spellings.

---

## How to reproduce

1. Download the source files (see **Data**) into:
   ```
   raw_data/injection/   2011-...2025-uic-injection-volumes.xlsx, all-2006-2010-uic-1012a.xls
   raw_data/earthquakes/ 2006.csv ... 2023.csv
   ```
2. Convert them to load-ready CSVs: `python scripts/prepare_data.py --raw raw_data --out output`
3. Copy the three CSVs from `output/` into MySQL's `secure_file_priv` folder.
4. Run the SQL scripts in order: `01_setup.sql` → `02_staging_tables.sql` → `03_final_tables.sql` → `04_load_and_clean.sql` → `05_analysis.sql`.

## Repository structure

```
├── README.md
├── scripts/
│   └── prepare_data.py        # combines raw Excel/CSV files into load-ready CSVs
├── sql/
│   ├── 01_setup.sql           # create database
│   ├── 02_staging_tables.sql  # raw staging tables + bulk load
│   ├── 03_final_tables.sql    # normalized schema with keys and constraints
│   ├── 04_load_and_clean.sql  # cleaning and transformation into final tables
│   └── 05_analysis.sql        # 7 analysis queries + dashboard views
└── images/
    └── dashboard.png          # Power BI dashboard screenshot
```

---

*Campbell Childers · University of Oklahoma, MIS*
