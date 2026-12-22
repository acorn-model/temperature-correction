# Temperature correction

These scripts correct a climate product's 2 m temperature to the ERA5 reanalysis. The corrected temperatures are inputs
to models of electricity load, generator outages and trade with neighboring grids, used in studies with
[ACORN](https://github.com/acorn-model/ACORN.jl), a production-cost model of New York's grid.

## Purpose

Models fitted to observed temperature, such as generator outage rates or electric-vehicle charging by temperature, give
wrong answers when a climate product is too cold. The zone temperatures from the Thermodynamic Global Warming (TGW)
simulations, for example, are 1.8 to 4.5 °C colder than NOAA's nClimGrid-Daily in New York's winters (December to
February, 2010 to 2019, both averaged over each zone's area). These scripts correct a product once, before any model
reads it. Every model can then be fitted to one reference and used with any product that has been corrected to it.

- `scripts/extract_era5.py` writes the reference: ERA5's hourly temperature in each zone, as a mean weighted by
  population.
- `scripts/correct.jl` corrects a product's tables of zone temperatures to the reference.
- `scripts/check.jl` tests the correction on years it wasn't fitted to, and `scripts/check_reference.py` compares ERA5
  and the corrected product with nClimGrid-Daily in New York's zones.

The corrected temperatures of TGW's historical simulation and its four 2020-2059 futures are published with
[NYLoadModel.jl](https://github.com/acorn-model/NYLoadModel.jl), in release `inputs-2026-12-22`.

The zones are New York's 11 load zones (A to K), 29 neighboring zones (ISO New England's eight load zones, Ontario and
20 transmission zones of PJM) and Montréal-Trudeau airport.

The method is quantile delta mapping (Cannon, Sobie and Murdock 2015). For each zone, day of the year and hour of the
day, it compares the product's historical distribution with the reference's, over the 31 days around that day in all
years, and adds the difference at each value's rank. The product's own change from the historical simulation to a future
one is kept at each rank. The product's weather on a given date need not match the reference's, so the method also
applies to climate models that follow their own weather. `docs/method.md` gives the choices, the tests and the limits.

## Journal reference

None yet.

## Data reference

- ERA5 hourly data on single levels from 1940 to present (Copernicus Climate Change Service, CC BY 4.0,
  https://doi.org/10.24381/cds.adbb2d47), read from the public copy that Earthmover keeps on AWS (bucket
  `earthmover-icechunk-era5`).
- TGW: Jones et al. (2022), IM3/HyperFACETS Thermodynamic Global Warming (TGW) Simulation Datasets (CC BY 4.0,
  https://doi.org/10.57931/1885756).
- nClimGrid-Daily (Durre et al. 2022, https://doi.org/10.25921/c4gt-r169), read by `check_reference.py` from NOAA's
  bucket `noaa-nclimgrid-daily-pds`.
- `data/places.csv`, the places and weights of the zones. New York's come from the Census Bureau's 2010 centers of
  population by county. The neighbors' come from the same source and from Form EIA-861's 2019 service territories (U.S.
  Energy Information Administration), and Ontario's from GeoNames' `cities15000` table (https://www.geonames.org/, CC BY
  4.0). `scripts/make_places.jl` builds the table.

## Installation

The scripts need [Julia](https://julialang.org) 1.12, installed with Juliaup, and [uv](https://docs.astral.sh/uv/),
which installs the Python packages of the two Python scripts. `extract_era5.py` is in Python because the copy of ERA5 is
in the Icechunk format, whose only Julia reader we found (Zarrs.jl) is experimental and not registered (December 2026).
From the repository's root:

```
julia +1.12 --project=. -e 'using Pkg; Pkg.instantiate()'
julia +1.12 --project=. test/runtests.jl
```

## Getting Started

Every table has a column `time` (UTC) and a column of temperatures in °C for each zone, without missing values, in a
`.csv`, `.parquet` or `.arrow` file. In a `.csv` file, times are written `2019-01-01 05:00:00`. The repository doesn't
extract the climate product. Its table should be averaged over the same places and weights as the reference and have the
names of the zones in `data/places.csv` as its columns. For other zones, write a table with the columns `zone`, `lat`,
`lon` and `weight`.

1. Extract the reference. This takes about two minutes for all zones and for 1979 to June 2026, where the copy ended in
   December 2026:

   ```
   uv run --script scripts/extract_era5.py data/places.csv 1979 2026 output/era5.arrow
   ```

2. Correct the product's historical simulation and any others. The years are those of the fit, here the full years of
   TGW's historical simulation after 1980:

   ```
   julia +1.12 -t 4 --project=. scripts/correct.jl --reference output/era5.arrow --years 1981-2019 \
       --historical <historical file> --out output/corrected <future file> ...
   ```

3. Test it. The first command fits the correction to one span of years and tests it on another. The second compares ERA5
   and the corrected product with nClimGrid-Daily. It covers New York's zones only, so its files need the columns A to
   K:

   ```
   julia +1.12 -t 4 --project=. scripts/check.jl --reference output/era5.arrow --historical <historical file> \
       --simulation <future file> --fit 1981-2000 --test 2001-2019 --out output/check.csv
   uv run --script scripts/check_reference.py 2010 2019 output/nclimgrid output/era5.arrow \
       output/corrected/<historical file>
   ```

## Contribution Guidelines

Open an issue or a pull request.

## License

MIT (`LICENSE`).
