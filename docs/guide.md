# Guide

Run every command from the repository's root. Files that you make can go in `output/`, which git ignores.

## The tables

The temperature tables all have the same form:

- a column `time`, in UTC;
- a column of temperatures in °C for each zone, with the zone's name as the header.

The file can be `.csv`, `.parquet` or `.arrow`. In a `.csv` file, write times as `2019-01-01 05:00:00`. The values can
be hourly or daily. Three rules apply:

- No value may be missing, and no time may appear twice.
- The reference and the product need values at the same hours of the day.
- The reference needs all of the product's zones. It may have more.

`extract_era5.jl` writes hourly values. For a daily or 3-hourly product, first reduce ERA5's table to the same times.

## The product's table

You make this table yourself, since each product has its own files. Average the product's 2 m temperature over the same
places, with the same weights, as the reference. The zones then differ only in the climate data.

If the averages differ, the correction also removes that difference. This is the case for the TGW temperatures of New
York's zones ([Method](method.md#settings)).

## Zones

`data/places.csv` lists the places that make up each zone:

| Column | Meaning |
|---|---|
| `zone` | the zone's name, which becomes the table's column |
| `name` | the place's name |
| `lat`, `lon` | its position in degrees, with east positive |
| `weight` | its weight in the zone's mean, such as its population |

The file covers 41 zones:

- **New York's 11 load zones (`A` to `K`):** counties, weighted by population.
- **29 zones around New York:** ISO New England's eight load zones, Ontario (`ON`) and 20 of PJM's transmission zones,
  weighted by population.
- **`montreal_trudeau`:** Montréal-Trudeau airport.

The county populations and positions are the Census Bureau's 2010 centers of population. The counties of each PJM zone
come from its utilities' service territories for 2019 (Form EIA-861, U.S. Energy Information Administration). Ontario's
places come from GeoNames' `cities15000` table (https://www.geonames.org/, CC BY 4.0). `scripts/make_places.jl` builds
the file.

For other zones, write your own table with these columns and give it to `extract_era5.jl`. The `name` column is optional.

## The ERA5 table

`correct.jl` and `check.jl` use a [published table](https://doi.org/10.5281/zenodo.25615925) of ERA5 unless you give
them another one with `--reference`. It has the 41 zones above, hourly from 1979 to June 2026. The first run downloads
it to `output/`, and every run checks that the file is the published one.

To use other zones or years, extract ERA5 yourself:

```
julia +1.12 -p 6 --project=. scripts/extract_era5.jl <places.csv> <first year> <last year> <table>
```

For each place, the script takes the nearest ERA5 cell that is at least half land, on ERA5's 0.25° grid. It then
averages the places of each zone with their weights. It stops if a place is more than 100 km from a land cell.

The table's extension (`.csv`, `.parquet` or `.arrow`) sets its format. ERA5's temperatures are instantaneous values at
each full hour.

The script reads the copy of ERA5 that NSF NCAR keeps on AWS, which starts in 1940 and needs no account. Each month is a
file for the whole globe, and only the parts with your places are downloaded. The number after `-p` is how many months
are read at once. With six, one year of the 41 zones takes about a minute and a half. For the zones in
`data/places.csv`, the script gives the published table's values.

The last year can be incomplete: in December 2026, the copy ended in September 2026.

## Correct a product

```
julia +1.12 -t 4 --project=. scripts/correct.jl --historical <file> --out <folder> [options] [<simulation file> ...]
```

`--historical` is the product's simulation of the past, which is compared with the reference. The files at the end are
other simulations by the same product, such as futures. All of them get the same correction.

| Option | Default | Meaning |
|---|---|---|
| `--historical` | required | the product's historical simulation |
| `--out` | required | the folder for the corrected tables; it can't be the folder that holds the originals |
| `--reference` | the published ERA5 table | the reference table |
| `--years` | the years that both tables have in full | the years to compare, such as `1981-2019` |
| `--half-window` | 15 | how many days on each side of a day count toward its distributions |
| `--block-years` | 20 | other simulations are corrected in blocks of about this many years; 0 corrects each as a whole |

The script writes a corrected copy of every file and prints the mean change in each season. `-t 4` runs it on four
threads.

[Method](method.md#settings) explains the defaults. Keep the blocks for a simulation that warms.

## Test the correction

```
julia +1.12 -t 4 --project=. scripts/check.jl --historical <file> --simulation <file> \
    --fit 1981-2000 --test 2001-2019 --out <table.csv>
```

This fits the correction to one span of years and tests it on another. All of these options are required. `--simulation`
is one of the product's futures. The script always uses the default window and blocks.

The table has a row for each `place` (the zone), `season` and `statistic`: the mean, and the 1st and 99th percentiles
(`p01` and `p99`). The other columns are in °C:

| Column | Meaning |
|---|---|
| `raw` | the product's error against the reference in the test years |
| `shift` | the error after subtracting the product's mean error in each month, a simpler correction |
| `corrected` | the error after the correction |
| `change_raw` | the product's own change from the historical simulation to `--simulation` |
| `change_corrected` | the same change after both are corrected |

The change is from the years of `--fit` and `--test` to the years equally far from the start of `--simulation`. For TGW,
that is from 1981–2019 to 2021–2059.

A good result has small errors in `corrected`. `change_raw` and `change_corrected` should be close, which means that the
correction kept the product's warming. The script prints the mean size of the errors over the zones, and the largest
difference between the two changes.

## Compare with station data

```
julia +1.12 --project=. scripts/check_reference.jl <first year> <last year> <cache folder> <reference file> [<product file> ...]
```

This compares daily temperatures with NOAA's nClimGrid-Daily, which rests on weather stations. It covers New York only,
so the files need the columns `A` to `K`, with hourly values. For each year, the script downloads five months (January,
February, July, August and December) of about 1.6 MB each to the cache folder.

For each zone and file, it prints the mean difference in December to February, on the coldest tenth of those days, and in
July and August. It also prints the correlation of the daily values in December to February.

## From Julia

The functions behind the scripts work on `DataFrame`s:

```julia
include("src/quantile_delta_mapping.jl")
include("src/tables.jl")
include("src/era5_table.jl")

reference, historical = read_table(era5_table()), read_table("historical.csv")
correction = fit_correction(reference, historical; years=1981:2019)
write_table("historical_corrected.csv", correct(correction, historical))
write_table("future_corrected.csv", correct(correction, read_table("future.csv"); block_years=20))
```

The [worked example](../notebooks/example.ipynb) uses them step by step. The comments in `src/quantile_delta_mapping.jl`
describe each argument.
