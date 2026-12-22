# /// script
# requires-python = ">=3.12"
# dependencies = ["icechunk>=2", "numcodecs[pcodec]>=0.16", "numpy>=2", "pandas>=2.2", "pyarrow>=16", "zarr>=3.1"]
# ///
"""Extract ERA5's hourly 2 m temperature as weighted means over sets of places, from the public copy of ERA5 on AWS
that Earthmover keeps in chunks of time series (bucket earthmover-icechunk-era5, no account needed).

Usage:
    uv run --script scripts/extract_era5.py <places.csv> <first year> <last year> <out.arrow>

<places.csv> has a row per place, with columns zone, lat, lon (degrees, east positive) and weight, such as a county's
population. Other columns are ignored. A zone's temperature is the weighted mean over its places of the nearest ERA5
land cell (0.25 degrees; land is a land-sea mask of at least 0.5). The script stops if a place is more than 100 km from a
land cell.

The output has a column time (UTC) and one per zone (deg C), for the hours of the years asked for that ERA5 has.
ERA5's values are instantaneous at each hour. This script is in Python because the archive's format, Icechunk, has only an
experimental reader in Julia (Zarrs.jl, December 2026).
"""
import pathlib
import sys

import icechunk
import numpy as np
import pandas as pd
import zarr

BUCKET, PREFIX, REGION = "earthmover-icechunk-era5", "icechunkV2", "us-east-1"
EPOCH = pd.Timestamp("1940-01-01")
LAND, MAX_KM = 0.5, 100.0


def open_era5():
    storage = icechunk.s3_storage(bucket=BUCKET, prefix=PREFIX, region=REGION, anonymous=True)
    session = icechunk.Repository.open(storage).readonly_session("main")
    return zarr.open_group(session.store, mode="r")["single/temporal"]


def nearest_land(lat, lon, land, y, x):
    """Row and column of the land cell nearest (y, x), and its distance in km."""
    i0, j0 = int(np.abs(lat - y).argmin()), int(np.abs((lon - x + 180) % 360 - 180).argmin())
    best = (np.inf, None, None)
    for i in range(max(i0 - 5, 0), min(i0 + 6, len(lat))):
        for j in (np.arange(j0 - 6, j0 + 7) % len(lon)):
            if land[i, j] >= LAND:
                dx = ((lon[j] - x + 180) % 360 - 180) * np.cos(np.radians(y))
                km = 111.2 * np.hypot(lat[i] - y, dx)
                best = min(best, (km, i, int(j)))
    return best


def main(places, first, last, out):
    p = pd.read_csv(places)
    g = open_era5()
    lat, lon, land = g["latitude"][:], g["longitude"][:], g["lsm"][:]
    cells = [nearest_land(lat, lon, land, y, x) for y, x in zip(p["lat"], p["lon"])]
    far = p[[km > MAX_KM for km, _, _ in cells]]
    if len(far):
        sys.exit(f"no land cell within {MAX_KM:g} km of: {far.to_dict('records')}")
    p["i"], p["j"] = [c[1] for c in cells], [c[2] for c in cells]
    print(f"{len(p)} places in {p['zone'].nunique()} zones, {len(set(zip(p['i'], p['j'])))} cells; the farthest cell is "
          f"{max(c[0] for c in cells):.0f} km from its place")

    t2m = g["t2m"]
    nt, ni, nj = t2m.chunks
    h0 = int((pd.Timestamp(f"{first}-01-01") - EPOCH) / pd.Timedelta(hours=1))
    h1 = min(int((pd.Timestamp(f"{last + 1}-01-01") - EPOCH) / pd.Timedelta(hours=1)), t2m.shape[0])
    zones = sorted(p["zone"].unique())
    total = p.groupby("zone")["weight"].sum()
    mean = np.zeros((h1 - h0, len(zones)))
    # whole chunks in space, eight chunks of time at once
    for (bi, bj), q in p.groupby([p["i"] // ni, p["j"] // nj]):
        for a in range(h0 - h0 % nt, h1, 8 * nt):
            s, e = max(a, h0), min(a + 8 * nt, h1)
            block = t2m[s:e, bi * ni:(bi + 1) * ni, bj * nj:(bj + 1) * nj].astype(float) - 273.15
            for z, i, j, w in zip(q["zone"], q["i"], q["j"], q["weight"]):
                mean[s - h0:e - h0, zones.index(z)] += w / total[z] * block[:, i - bi * ni, j - bj * nj]
    if not np.isfinite(mean).all():
        sys.exit(f"{(~np.isfinite(mean)).any(axis=1).sum()} hours have no value")
    table = pd.DataFrame(mean.round(3), columns=zones)
    table.insert(0, "time", pd.date_range(EPOCH + pd.Timedelta(hours=h0), periods=h1 - h0, freq="h"))
    pathlib.Path(out).parent.mkdir(parents=True, exist_ok=True)
    table.to_feather(out, compression="uncompressed")
    print(f"{len(table)} hours, {table['time'].iloc[0]} to {table['time'].iloc[-1]} UTC, in {out}")


if __name__ == "__main__":
    if len(sys.argv) != 5:
        sys.exit(__doc__)
    main(sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4])
