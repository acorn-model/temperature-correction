# Temperature correction

[![Tests](https://github.com/acorn-model/temperature-correction/actions/workflows/tests.yml/badge.svg?branch=main)](https://github.com/acorn-model/temperature-correction/actions/workflows/tests.yml)
[![Coverage](https://codecov.io/gh/acorn-model/temperature-correction/branch/main/graph/badge.svg)](https://codecov.io/gh/acorn-model/temperature-correction)
[![DOI](https://zenodo.org/badge/DOI/10.5281/zenodo.25616984.svg)](https://doi.org/10.5281/zenodo.25616984)

These scripts bias-correct the 2m air temperature of a climate product relative to the ERA5 reanalysis ([Hersbach et al.
2020](https://doi.org/10.1002/qj.3803)). They work on tables of hourly or daily temperatures, with a column for each
place or zone.

Use them when a model is fitted to observed temperatures and then run on climate simulations. Models of electricity
load, power plant outages and electric vehicle charging are examples.

The error can be large. The Thermodynamic Global Warming (TGW) simulations ([Jones et al.
2022](https://doi.org/10.57931/1885756)), for example, are 1.8 to 4.5 °C colder than the station-based dataset
nClimGrid-Daily ([Durre et al. 2022](https://doi.org/10.25921/c4gt-r169)) in New York's load zones in winter (December
to February, 2010 to 2019, both averaged over each zone's area).

![Hourly winter temperatures in two of New York's zones: ERA5, TGW as published and TGW corrected](docs/assets/winter.png)

The plot is from the [worked example](notebooks/example.ipynb). It shows years that the correction was not fitted to.

## What goes in and what comes out

| Table | Holds | Comes from |
|---|---|---|
| Reference | temperatures in each zone, from [ERA5's hourly data](https://doi.org/10.24381/cds.adbb2d47) | [a published table](https://doi.org/10.5281/zenodo.25615925) of 41 zones, or `scripts/extract_era5.jl` for others |
| Historical simulation | the product's temperatures in the same zones, in the past | you |
| Other simulations (optional) | futures of the same product, for example | you |

`scripts/correct.jl` writes a corrected copy of each of the product's tables, with the same name, columns and format.
The product can be any climate model, downscaled dataset or reanalysis.

## How it works

1. For each zone, day of the year and hour of the day, take the temperatures at that hour in the 31 days around that
   day, in all years. Do this for ERA5 and for the product's historical simulation.
2. Compare the two distributions. ERA5's quantile minus the product's is the correction at that quantile.
3. Add to each value of a simulation the correction at the value's rank within that simulation.

The correction can therefore differ between cold and mild days, seasons, and day and night. A future simulation keeps
its own change from the historical one at each rank. We use quantile delta mapping for the bias correction ([Cannon,
Sobie and Murdock 2015](https://doi.org/10.1175/JCLI-D-14-00754.1)).

Only distributions are compared, so the product's weather on a given date doesn't have to match the observed weather.
The method also applies to climate models that follow their own weather.

## Installation

You need [Julia](https://julialang.org) 1.12. The instructions below assume this was installed with Juliaup.

```
git clone https://github.com/acorn-model/temperature-correction.git
cd temperature-correction
julia +1.12 --project=. -e 'using Pkg; Pkg.instantiate()'
julia +1.12 --project=. test/runtests.jl
```

## Quick start

Correct the product's historical simulation and any others. `--years` gives the years in which the historical simulation
is compared with ERA5:

```
julia +1.12 -t 4 --project=. scripts/correct.jl --years 1981-2019 \
    --historical <historical file> --out output/corrected <future file> ...
```

The first run downloads the [published ERA5 table](https://doi.org/10.5281/zenodo.25615925) (56 MB). It has the zones
in `data/places.csv`, hourly from 1979 to June 2026.

For other zones or years, make your own table from ERA5 and give it with `--reference`. This needs no account and takes
about a minute and a half per year:

```
julia +1.12 -p 6 --project=. scripts/extract_era5.jl <places.csv> 1981 2019 output/era5.parquet
```

## Documentation

- [Worked example](notebooks/example.ipynb): TGW in New York's zones, from the published tables to the corrected ones.
- [Guide](docs/guide.md): the format of the tables, your own zones, and each script's options.
- [Method](docs/method.md): the correction, the reasons for its settings, its accuracy and its limits.

## Corrected TGW temperatures

Hourly temperatures from TGW's historical simulation and its four 2020–2059 futures, corrected with these scripts, are in
[release `inputs-2026-12-22`](https://github.com/acorn-model/NYLoadModel.jl/releases/tag/inputs-2026-12-22) of
NYLoadModel.jl. They cover New York's 11 load zones, 29 zones in New England, PJM and Ontario, and Montréal-Trudeau
airport. [NYLoadModel.jl](https://github.com/acorn-model/NYLoadModel.jl) turns them into load, and
[ACORN.jl](https://github.com/acorn-model/ACORN.jl) uses them to simulate New York's power system.

## Data sources

- **ERA5:** hourly data on single levels from 1940 to present, Copernicus Climate Change Service, CC BY 4.0
  (https://doi.org/10.24381/cds.adbb2d47). The script reads the public copy that NSF NCAR keeps on AWS
  (https://doi.org/10.5065/BH6N-5N20).
- **ERA5 in the 41 zones:** Srikrishnan (2026), ERA5 hourly 2m temperature for New York State's power system zones and
  neighboring power systems, 1979 to June 2026, CC BY 4.0 (https://doi.org/10.5281/zenodo.25615925).
- **TGW:** Jones et al. (2022), IM3/HyperFACETS Thermodynamic Global Warming (TGW) Simulation Datasets, CC BY 4.0
  (https://doi.org/10.57931/1885756).
- **nClimGrid-Daily:** Durre et al. (2022), https://doi.org/10.25921/c4gt-r169, used only to check the results.
- **Zones:** [the guide](docs/guide.md#zones) gives the sources of `data/places.csv`.

## Citation

If you use these scripts, cite the release that you used. Each release has its own DOI on Zenodo, listed at
https://doi.org/10.5281/zenodo.25616984. Version 1.0.0 is https://doi.org/10.5281/zenodo.25616985. GitHub gives the
reference under "Cite this repository", from `CITATION.cff`.

If you use the published ERA5 table, cite it too (https://doi.org/10.5281/zenodo.25615925).

## License

MIT (`LICENSE`). Questions and suggestions are welcome as issues or pull requests.
