# /// script
# requires-python = ">=3.12"
# dependencies = ["numpy>=2", "pandas>=2.2", "pyarrow>=16"]
# ///
"""Compare the reference, and any product, with NOAA's nClimGrid-Daily over New York's zones.

Usage:
    uv run --script scripts/check_reference.py <first year> <last year> <cache folder> <reference file> [<product file> ...]

nClimGrid-Daily's county averages rest on weather stations and are downloaded to the cache folder (public, no account:
bucket noaa-nclimgrid-daily-pds, EpiNOAA/v1-0-0, one file of about 1.6 MB per month). A zone's temperature is the
weighted mean of its counties' (data/places.csv). Both are compared as the mean of a day's highest and lowest
temperature, the day ending at 7 a.m. Eastern Standard Time (12:00 UTC), as at most of the cooperative stations. Prints,
for each zone, the mean difference in December-February, on the coldest tenth of those days, and in July-August, and the
correlation of the daily values in December-February.
"""
import pathlib
import sys
import urllib.request

import pandas as pd

URL = "https://noaa-nclimgrid-daily-pds.s3.amazonaws.com/EpiNOAA/v1-0-0/parquet/cty/YEAR={y}/STATUS=scaled/{y}{m:02d}.parquet"
MONTHS = (1, 2, 7, 8, 12)
HERE = pathlib.Path(__file__).resolve().parent


def read(path):
    t = pd.read_csv(path, parse_dates=["time"]) if str(path).endswith(".csv") else (
        pd.read_parquet(path) if str(path).endswith(".parquet") else pd.read_feather(path))
    return t.set_index("time") if "time" in t.columns else t


def midrange(s):
    g = s.groupby((s.index - pd.Timedelta(hours=12)).floor("D") + pd.Timedelta(days=1))
    return ((g.max() + g.min()) / 2)[g.count() == 24]


def main(first, last, cache, *files):
    cache = pathlib.Path(cache)
    cache.mkdir(parents=True, exist_ok=True)
    months = []
    for y in range(first, last + 1):
        for m in MONTHS:
            f = cache / f"{y}{m:02d}.parquet"
            if not f.exists():
                urllib.request.urlretrieve(URL.format(y=y, m=m), f)
            t = pd.read_parquet(f)
            months.append(t[t["postal_code"] == "NY"])
    t = pd.concat(months)
    t["county"] = t["region_name"].str.replace("NY: ", "").str.replace(" County", "").str.strip()
    t["mid"] = (pd.to_numeric(t["tmax"]) + pd.to_numeric(t["tmin"])) / 2
    t["date"] = pd.to_datetime(t["date"])
    counties = t.pivot_table(index="date", columns="county", values="mid")
    places = pd.read_csv(HERE.parent / "data" / "places.csv")
    tables = {f: read(f) for f in files}        # by path: a product's file and its corrected one can share a name
    for zone in "ABCDEFGHIJK":
        p = places[places["zone"] == zone]
        missing = set(p["name"]) - set(counties.columns)
        if missing:
            sys.exit(f"nClimGrid-Daily has no county {sorted(missing)}")
        observed = (counties[p["name"].tolist()] * p["weight"].values).sum(axis=1) / p["weight"].sum()
        for name, x in tables.items():
            d = pd.concat({"o": observed, "x": midrange(x[zone].astype(float))}, axis=1, sort=True).dropna()
            winter, summer = d[d.index.month.isin([12, 1, 2])], d[d.index.month.isin([7, 8])]
            cold = winter[winter["o"] <= winter["o"].quantile(0.1)]
            print(f"{zone} {name}: Dec-Feb {(winter.x - winter.o).mean():+.1f}, coldest tenth {(cold.x - cold.o).mean():+.1f}, "
                  f"Jul-Aug {(summer.x - summer.o).mean():+.1f} °C, r {winter.x.corr(winter.o):.3f}")


if __name__ == "__main__":
    if len(sys.argv) < 5:
        sys.exit(__doc__)
    main(int(sys.argv[1]), int(sys.argv[2]), *sys.argv[3:])
