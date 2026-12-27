"""
get_data.py - Download payment statistics from the ECB Data Portal (dataset PAY)
and save a clean, tidy CSV ready to load into PostgreSQL.

Usage (from the project folder):
    python3 get_data.py

Output:
    data/raw/pay_raw.csv      -> the file exactly as returned by the ECB API
    data/ecb_payments.csv     -> clean file, one row per country / instrument /
                                 role / fraud flag / unit / half-year

Only the Python standard library is used: nothing to install.

Series key of the PAY dataset (ECB_PAY1):
    FREQ . REF_AREA . COUNT_AREA . TYP_TRNSCTN . RL_TRNSCTN . FRD_TYP . TRANSFORMATION . UNIT_MEASURE
    e.g. PAY.H.IT.W0.CP0.1.F.N.EUR = half-yearly, Italy, world counterpart,
         card payments, payer's PSP, fraud, non transformed, euro
"""

import csv
import io
import os
import sys
import urllib.error
import urllib.request

API = "https://data-api.ecb.europa.eu/service/data/PAY/"
START_PERIOD = "2014"

# Half-yearly, all countries, counterpart = world, main instruments,
# payer's (1) and payee's (2) PSP, totals (_Z) and fraud (F), raw values, number + euro.
KEY = "H..W0.CP0+CT0+DD+EMP0+CHQ+TOTL1.1+2._Z+F.N.PN+EUR"
# Fallback if the API does not accept the key above: download wider, filter here.
KEY_WIDE = "H..W0....N."

DIMENSIONS = ["FREQ", "REF_AREA", "COUNT_AREA", "TYP_TRNSCTN",
              "RL_TRNSCTN", "FRD_TYP", "TRANSFORMATION", "UNIT_MEASURE"]

INSTRUMENTS = {
    "CP0": "Card payments",
    "CT0": "Credit transfers",
    "DD": "Direct debits",
    "EMP0": "E-money payments",
    "CHQ": "Cheques",
    "TOTL1": "Total (excl. cash withdrawals)",
}
UNITS = {"PN", "EUR"}
ROLES = {"1", "2"}
FRAUD = {"_Z", "F"}

AREAS = {
    "U2": "Euro area", "B0": "European Union",
    "AT": "Austria", "BE": "Belgium", "BG": "Bulgaria", "CY": "Cyprus",
    "CZ": "Czechia", "DE": "Germany", "DK": "Denmark", "EE": "Estonia",
    "ES": "Spain", "FI": "Finland", "FR": "France", "GR": "Greece",
    "HR": "Croatia", "HU": "Hungary", "IE": "Ireland", "IT": "Italy",
    "LT": "Lithuania", "LU": "Luxembourg", "LV": "Latvia", "MT": "Malta",
    "NL": "Netherlands", "PL": "Poland", "PT": "Portugal", "RO": "Romania",
    "SE": "Sweden", "SI": "Slovenia", "SK": "Slovakia",
}
AGGREGATES = {"U2", "B0"}


def download(key):
    url = f"{API}{key}?format=csvdata&startPeriod={START_PERIOD}"
    print(f"Downloading: {url}")
    req = urllib.request.Request(url, headers={"Accept": "text/csv",
                                               "User-Agent": "portfolio-project"})
    try:
        with urllib.request.urlopen(req, timeout=300) as resp:
            return resp.read().decode("utf-8-sig")
    except urllib.error.HTTPError as e:
        print(f"  HTTP error {e.code}: {e.reason}")
        return None
    except urllib.error.URLError as e:
        reason = str(e.reason)
        print(f"  Connection error: {reason}")
        if "CERTIFICATE" in reason.upper():
            print("  -> SSL certificates missing. If you installed Python from python.org,\n"
                  "     open Applications > Python 3.x and double-click 'Install Certificates.command'.")
        sys.exit(1)


def split_key(row):
    """Fill the dimension columns from KEY (e.g. PAY.H.IT.W0.CP0.1._Z.N.EUR) if missing."""
    parts = row.get("KEY", "").split(".")
    if len(parts) == len(DIMENSIONS) + 1:
        for dim, val in zip(DIMENSIONS, parts[1:]):
            row.setdefault(dim, val)
            if not row[dim]:
                row[dim] = val
    return row


def period_fields(tp):
    """'2023-S1' -> (2023, 1, '2023-01-01'); '2023-S2' -> (2023, 2, '2023-07-01')."""
    tp = tp.strip()
    if "-S" in tp:
        year, half = tp.split("-S")
    elif "-H" in tp:
        year, half = tp.split("-H")
    else:
        return None
    year, half = int(year), int(half)
    return year, half, f"{year}-{'01' if half == 1 else '07'}-01"


def main():
    os.makedirs("data/raw", exist_ok=True)

    text = download(KEY)
    if not text or len(text.splitlines()) < 2:
        print("No data with the precise key, trying the wider download (may take a minute)...")
        text = download(KEY_WIDE)
    if not text or len(text.splitlines()) < 2:
        print("The API returned no data.")
        sys.exit(1)

    with open("data/raw/pay_raw.csv", "w", encoding="utf-8", newline="") as f:
        f.write(text)

    reader = csv.DictReader(io.StringIO(text))
    columns = reader.fieldnames or []
    missing = [c for c in ["TIME_PERIOD", "OBS_VALUE"] if c not in columns]
    if missing or ("KEY" not in columns and "TYP_TRNSCTN" not in columns):
        print("Unexpected file format. Columns found:")
        print("  " + ", ".join(columns))
        sys.exit(1)

    out_rows, skipped = [], 0
    for row in reader:
        row = split_key(row)
        if (row.get("FREQ") != "H" or row.get("COUNT_AREA") != "W0"
                or row.get("TRANSFORMATION") != "N"
                or row.get("TYP_TRNSCTN") not in INSTRUMENTS
                or row.get("RL_TRNSCTN") not in ROLES
                or row.get("FRD_TYP") not in FRAUD
                or row.get("UNIT_MEASURE") not in UNITS):
            skipped += 1
            continue
        value = (row.get("OBS_VALUE") or "").strip()
        per = period_fields(row.get("TIME_PERIOD", ""))
        if value in ("", "NaN") or per is None:
            skipped += 1
            continue
        area = row["REF_AREA"]
        year, half, pdate = per
        out_rows.append({
            "area_code": area,
            "area_name": AREAS.get(area, area),
            "is_aggregate": area in AGGREGATES or area not in AREAS,
            "instrument_code": row["TYP_TRNSCTN"],
            "instrument": INSTRUMENTS[row["TYP_TRNSCTN"]],
            "psp_role": int(row["RL_TRNSCTN"]),
            "is_fraud": row["FRD_TYP"] == "F",
            "unit": "number" if row["UNIT_MEASURE"] == "PN" else "eur",
            "period": row["TIME_PERIOD"].strip(),
            "year": year,
            "half": half,
            "period_start": pdate,
            "value_mln": float(value),
        })

    if not out_rows:
        print("No rows left after filtering. Columns found: " + ", ".join(columns))
        sys.exit(1)

    out_rows.sort(key=lambda r: (r["area_code"], r["instrument_code"], r["psp_role"],
                                 r["is_fraud"], r["unit"], r["period_start"]))
    with open("data/ecb_payments.csv", "w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(out_rows[0].keys()))
        w.writeheader()
        w.writerows(out_rows)

    # Summary to check the download
    areas = sorted({r["area_code"] for r in out_rows})
    periods = sorted({r["period"] for r in out_rows})
    fraud_periods = sorted({r["period"] for r in out_rows if r["is_fraud"]})
    print("\nDone: data/ecb_payments.csv")
    print(f"  rows kept: {len(out_rows):,}  (skipped {skipped:,})")
    print(f"  areas ({len(areas)}): {' '.join(areas)}")
    print(f"  periods: {periods[0]} -> {periods[-1]}")
    if fraud_periods:
        print(f"  fraud data: {fraud_periods[0]} -> {fraud_periods[-1]}")
    for code, name in INSTRUMENTS.items():
        n = sum(1 for r in out_rows if r["instrument_code"] == code)
        print(f"  {name:<32} {n:>6,} rows")


if __name__ == "__main__":
    main()
