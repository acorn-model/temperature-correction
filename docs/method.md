# Method

## What is corrected

The scripts correct 2 m air temperature, hourly or daily, in a zone or at one site. They compare two records of the same
zone: the product's historical simulation and ERA5 over the same years, 1981 to 2019 for the Thermodynamic Global
Warming (TGW) simulations. Wind, solar radiation, humidity and precipitation are not corrected.

## The correction

For each zone, day of the year and hour of the day (UTC), the values within 15 days of that day, in all years, make up a
distribution: 31 days times 39 years, or 1,209 values for TGW. The correction at probability p is ERA5's quantile at p
minus the product's. It is computed at 25 probabilities from 0.005 to 0.995 and interpolated between them. Below 0.005
and above 0.995 it is held constant. 29 February counts as 28 February.

To correct a simulation, each value's rank in the simulation's own distribution for that day and hour is expressed as a
probability, and the correction at that probability is added. A future simulation's change from the historical one is
therefore kept at each rank. This is quantile delta mapping (Cannon, Sobie and Murdock 2015,
https://doi.org/10.1175/JCLI-D-14-00754.1) in its additive form.

The historical simulation is corrected as a whole. A future simulation is corrected in blocks of about 20 years, each
ranked separately. Within a simulation that warms, late years would otherwise take the high ranks and early years the
low ones, and the correction would change the trend. In New York City's summers (zone J), TGW's hottest scenario
(`rcp85hotter`) warms by 0.85 °C from 2021–2039 to 2041–2059. The corrected warming is 0.70 °C without blocks and 0.83
°C with them. The cost is a step where two blocks meet: from 2039 to 2040 the annual mean of the correction changes by
up to 0.47 °C (Long Island, zone K), against at most 0.38 °C between other consecutive years.

## Choices

- The correction depends on the rank because TGW's error is larger in cold weather. A shift of each month's mean
  corrects the mean equally well, but the 1st percentile of winter temperature is then still off by 2.2 °C on average
  over New York's zones and 2.4 °C over the neighbors'.
- It is fitted by hour of the day because the error differs between day and night and the load models use each hour's
  temperature.
- ERA5 is the reference because it is hourly, has no gaps, covers the United States and Canada and is updated, so the
  same record serves for fitting models and for correcting products. It is a reanalysis, a model constrained by
  observations, and has errors of its own (see Tests and Limits).
- The 29 neighboring zones and Montréal have the same places and weights in both records (`data/places.csv`). New York's
  zones don't: their TGW temperatures are averages over each zone's area, and ERA5 is averaged with county populations.
  The correction also removes the difference between the two averages, about 1.2 °C in winter in the Capital and Hudson
  Valley zones (F and G) and at most 0.4 °C in the others.

## Tests

`scripts/check.jl` fits the correction to 1981 to 2000 and applies it to 2001 to 2019. For each zone, the error is the
difference from ERA5 in the season's mean, or in the 1st percentile of its hourly temperatures (the 99th in summer). The
table gives its absolute value averaged over the zones, in °C.

| | TGW | Monthly shift | Corrected |
|---|---|---|---|
| New York's 11 zones, December to February, mean | 3.64 | 0.26 | 0.27 |
| New York's 11 zones, December to February, 1st percentile | 5.63 | 2.20 | 0.33 |
| New York's 11 zones, June to August, mean | 1.56 | 0.08 | 0.10 |
| New York's 11 zones, June to August, 99th percentile | 1.07 | 1.42 | 0.19 |
| 29 neighboring zones, December to February, mean | 3.49 | 0.35 | 0.36 |
| 29 neighboring zones, December to February, 1st percentile | 5.62 | 2.37 | 0.34 |
| 29 neighboring zones, June to August, mean | 1.21 | 0.13 | 0.15 |
| 29 neighboring zones, June to August, 99th percentile | 0.61 | 1.02 | 0.36 |
| Montréal, December to February, mean | 4.39 | 0.28 | 0.30 |
| Montréal, December to February, 1st percentile | 6.12 | 1.86 | 0.21 |

In summer the shift makes the 99th percentile worse, because TGW's error is smaller in the hottest hours than on
average.

The same script compares the warming of a future simulation before and after the correction. For TGW's hottest scenario
(2021 to 2059 less 1981 to 2019), the seasonal means agree within 0.01 °C in every zone, and the 1st and 99th
percentiles within 0.24 °C.

xsdba, a Python package with the same method, was compared at 11:00 UTC for zones A and J and Ontario. The means agree
within 0.01 °C. Single hours differ by 0.23 to 0.36 °C (root mean square) and by up to 3 °C. Most of the difference
comes from one choice: by default, xsdba ranks a value among its own calendar day's values in all years (39 for TGW),
and these scripts rank it among those of the 31-day window. With xsdba's quantile differences ranked over the window,
the root-mean-square difference is 0.02 °C.

`scripts/check_reference.py` compares daily temperatures (the mean of the day's highest and lowest) with NOAA's
nClimGrid-Daily, county averages of a grid interpolated from station observations, in New York's zones in 2010 to 2019.
Counties are weighted by population:

| Mean difference from nClimGrid-Daily (°C) | December to February | July and August |
|---|---|---|
| TGW | -4.5 to -2.4 | -2.1 to +0.1 |
| ERA5 | within 0.5, but -1.0 in New York City | -0.4 to +0.9 |
| TGW, corrected | within 0.4, but -1.1 in New York City | -0.6 to +0.9 |

With the counties weighted by area, as TGW's zone averages are, TGW's differences are -4.5 to -1.8 °C in winter and -1.8
to +0.5 °C in summer.

## Limits

- The corrected product has ERA5's own errors, such as the 1 °C in New York City's winters.
- On the coldest tenth of nClimGrid-Daily's winter days, ERA5 differs from it by -1.4 to +1.4 °C, depending on the zone,
  and corrected TGW by -0.8 to +1.8 °C. The simulation's coldest days are not always the observed ones, which makes it
  look warmer in this comparison. We didn't separate this effect from a real warm error on cold days.
- The correction assumes that the product's error at a rank is the same in a warmer climate.
- Each zone is corrected separately. The correlation between zones comes from the product. For TGW it stays close to
  ERA5's: hourly winter temperatures in the Capital zone (F) and New York City (J) have a correlation of 0.92 in ERA5,
  0.89 in TGW and 0.89 after the correction (December to February, 2001 to 2019).
- Values beyond the 0.5th and 99.5th percentiles take the correction at those percentiles, so the correction of the most
  extreme hours is less certain.
- Temperature is corrected without the variables that depend on it. Relative humidity computed from the product's
  specific humidity and the corrected temperature would differ from the product's own.

## Related software

In Python, [xsdba](https://github.com/Ouranosinc/xsdba) has quantile delta mapping; for the comparison above it was
given one hour of the day. In Julia, [ClimateTools.jl](https://github.com/JuliaClimate/ClimateTools.jl) has several bias
corrections, among them quantile mapping by day of the year with the trend removed first. As of version 0.27 (July
2026), it has no quantile delta mapping and doesn't treat the hours of the day separately.
