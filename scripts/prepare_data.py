"""
prepare_data.py
---------------
Converts the raw Oklahoma Corporation Commission (OCC) injection files and the
Oklahoma Geological Survey (OGS) earthquake catalog into three clean CSV files
that MySQL can bulk-load with LOAD DATA INFILE.

This script only reshapes files (combines years, standardizes layouts, marks
blanks as NULL). All cleaning and business logic happens in SQL (see /sql).

Expected input layout:
    raw_data/injection/2011-uic-injection-volumes.xlsx ... 2025-uic-injection-volumes.xlsx
    raw_data/injection/all-2006-2010-uic-1012a.xls
    raw_data/earthquakes/2006.csv ... 2023.csv

Output:
    output/uic_injection_2011_2025.csv   (matches stg_inj_modern, 57 columns)
    output/uic_injection_2006_2010.csv   (matches stg_inj_legacy, 11 columns)
    output/ok_earthquakes_2006_2023.csv  (matches stg_earthquakes, 14 columns)

Usage:
    python prepare_data.py --raw raw_data --out output
"""

import argparse
import csv
import re
from pathlib import Path

import pandas as pd

NULL = "\\N"  # MySQL LOAD DATA reads an unquoted \N as NULL


def clean_text(df: pd.DataFrame) -> pd.DataFrame:
    """Trim whitespace, flatten line breaks, replace backslashes, and turn blanks into NULL."""
    def fix(col: pd.Series) -> pd.Series:
        col = col.astype("object")
        text = (col.astype(str)
                   .str.replace(r"[\r\n]+", " ", regex=True)
                   .str.replace("\\", "/", regex=False)   # MySQL treats \ as an escape character
                   .str.strip())
        return col.where(col.isna(), text)
    df = df.apply(fix)
    return df.replace("", None)


def write_csv(df: pd.DataFrame, path: Path) -> None:
    df.to_csv(path, index=False, header=False, na_rep=NULL,
              quoting=csv.QUOTE_MINIMAL, lineterminator="\n")
    print(f"  wrote {path.name}: {len(df):,} rows")


def prepare_modern_injection(src: Path, out: Path) -> None:
    """2011-2025 files: 56 columns each (monthly volumes and pressures). Stack them in order."""
    files = sorted(src.glob("*-uic-injection-volumes.xlsx"),
                   key=lambda f: re.search(r"(\d{4})-uic", f.name).group(1))
    parts = []
    for f in files:
        df = pd.read_excel(f, dtype=str)
        if len(df.columns) != 56:
            raise ValueError(f"{f.name} has {len(df.columns)} columns, expected 56")
        df.columns = range(56)            # load by position; header names changed over the years
        df[56] = f.name                   # source_file column for traceability
        parts.append(df)
        print(f"  {f.name}: {len(df):,} rows")
    write_csv(clean_text(pd.concat(parts, ignore_index=True)), out / "uic_injection_2011_2025.csv")


def prepare_legacy_injection(src: Path, out: Path) -> None:
    """2006-2010 file: one row per well per year (10 columns)."""
    f = src / "all-2006-2010-uic-1012a.xls"
    df = pd.read_excel(f, dtype=str)
    df["source_file"] = f.name
    write_csv(clean_text(df), out / "uic_injection_2006_2010.csv")


EQ_COLUMNS = ["event_id", "origin_time", "latitude", "longitude", "depth_km", "magnitude",
              "magnitude_type", "magnitude_source", "max_mmi", "county", "state", "status",
              "catalog_format", "source_file"]


def prepare_earthquakes(src: Path, out: Path) -> None:
    """OGS catalog: 2006-2017 use a 30-column legacy layout, 2018+ a 15-column current layout.
    Map both into one standard layout and record which format each row came from."""
    parts = []
    for f in sorted(src.glob("*.csv")):
        d = pd.read_csv(f, dtype=str)
        if "event_id" in d.columns:                      # current layout (2018+)
            o = pd.DataFrame({
                "event_id": d["event_id"].where(d["event_id"] != "0"),   # 0 = placeholder, no real ID
                "origin_time": d["origintime"], "latitude": d["latitude"], "longitude": d["longitude"],
                "depth_km": d["depth_km"], "magnitude": d["magnitude"], "magnitude_type": None,
                "magnitude_source": d["magnitude_source"], "max_mmi": d["max_mmi"],
                "county": d["county"], "state": d["state"], "status": d["status"],
                "catalog_format": "current"})
        else:                                            # legacy layout (2006-2017)
            o = pd.DataFrame({
                "event_id": d["id"], "origin_time": d["origintime"], "latitude": d["latitude"],
                "longitude": d["longitude"], "depth_km": d["depth"], "magnitude": d["prefmag"],
                "magnitude_type": d["pmag_type"], "magnitude_source": d["pmag_src"],
                "max_mmi": d["max_mmi"], "county": d["county"], "state": None, "status": None,
                "catalog_format": "legacy"})
        o["source_file"] = f.name
        parts.append(o[EQ_COLUMNS])
        print(f"  {f.name}: {len(o):,} rows")
    write_csv(clean_text(pd.concat(parts, ignore_index=True)), out / "ok_earthquakes_2006_2023.csv")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--raw", default="raw_data", help="folder with injection/ and earthquakes/ subfolders")
    ap.add_argument("--out", default="output", help="folder for the cleaned CSVs")
    args = ap.parse_args()
    raw, out = Path(args.raw), Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    print("Injection 2011-2025:")
    prepare_modern_injection(raw / "injection", out)
    print("Injection 2006-2010:")
    prepare_legacy_injection(raw / "injection", out)
    print("Earthquakes 2006-2023:")
    prepare_earthquakes(raw / "earthquakes", out)


if __name__ == "__main__":
    main()
