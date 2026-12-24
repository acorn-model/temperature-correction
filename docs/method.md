# Method

The scripts correct 2 m air temperature by quantile delta mapping (Cannon, Sobie and Murdock 2015,
https://doi.org/10.1175/JCLI-D-14-00754.1), in its additive form. They don't correct wind, solar radiation, humidity or
precipitation.

- [The correction](#the-correction)
- [Settings](#settings)
- [Accuracy](#accuracy)
- [Limits](#limits)
- [Related software](#related-software)

## The correction

The scripts compare two records of the same zone over the same years: the product's historical simulation and ERA5. For
the Thermodynamic Global Warming (TGW) simulations, the years are 1981 to 2019.

**Distributions.** Each zone, day of the year and hour of the day (UTC) has its own distribution in each record. It holds
the values at that hour within 15 days of that day, in all years. For TGW that is 31 days times 39 years, or 1,209
values. 29 February counts as 28 February.

**Correction.** At probability p, the correction is ERA5's quantile at p minus the product's. It is computed at 25
probabilities from 0.005 to 0.995, and interpolated between them. Beyond those two, it stays constant.

**Applying it.** Each value of a simulation is ranked within the simulation's own distribution for that day and hour,
which also covers 31 days. The rank gives a probability, and the correction at that probability is added to the value.
A future simulation therefore keeps its change from the historical one at each rank.

**Blocks of years.** The historical simulation is corrected as a whole. Other simulations are corrected in blocks of
about 20 years, each ranked separately. The reason is given below.

## Settings

**Why the correction depends on the rank.** TGW's error is larger in cold weather than in mild weather. Shifting each
month by its mean error corrects the mean equally well. But the 1st percentile of winter temperature is then still off by
2.2 °C on average over New York's zones, and by 2.4 °C over the neighboring zones.

**Why each hour of the day has its own correction.** The error differs between day and night, and models of load use each
hour's temperature.

**Why ERA5 is the reference.** It is hourly, has no gaps, covers the United States and Canada, and is updated. One record
can then serve both to fit models and to correct products. ERA5 is a reanalysis, which is a model constrained by
observations, so it has errors of its own.

**Why blocks of 20 years.** When a simulation warms, its late years take the high ranks and its early years the low ones.
Because the correction differs between ranks, it would then change the warming within the simulation.

New York City's summers in TGW's hottest scenario (`rcp85hotter`) show the effect. The table gives the warming from
2021–2039 to 2041–2059:

| | Warming (°C) |
|---|---|
| TGW | 0.85 |
| Corrected without blocks | 0.70 |
| Corrected in blocks of 20 years | 0.83 |

The cost is a step where two blocks meet. From 2039 to 2040, the annual mean of the correction changes by up to 0.47 °C
(Long Island), against at most 0.38 °C between other consecutive years.

**Averages over zones.** The 29 neighboring zones and Montréal have the same places and weights in TGW's table and
ERA5's. New York's zones don't: their TGW temperatures are averages over each zone's area, and ERA5 is averaged with
county populations. The correction also removes the difference between the two averages. In winter, that is about 1.2 °C
in the Capital and Hudson Valley zones (F and G) and at most 0.4 °C in the others.

## Accuracy

### Years left out of the fit

`scripts/check.jl` fits the correction to 1981 to 2000 and applies it to 2001 to 2019. For each zone, the error is the
difference from ERA5 in the season's mean, or in a percentile of its hourly temperatures. The table gives the error's
absolute value averaged over the zones, in °C. "Monthly shift" subtracts TGW's mean error in each month.

| | TGW | Monthly shift | Corrected |
|---|---|---|---|
| **New York's 11 zones** | | | |
| December to February, mean | 3.64 | 0.26 | 0.27 |
| December to February, 1st percentile | 5.63 | 2.20 | 0.33 |
| June to August, mean | 1.56 | 0.08 | 0.10 |
| June to August, 99th percentile | 1.07 | 1.42 | 0.19 |
| **29 neighboring zones** | | | |
| December to February, mean | 3.49 | 0.35 | 0.36 |
| December to February, 1st percentile | 5.62 | 2.37 | 0.34 |
| June to August, mean | 1.21 | 0.13 | 0.15 |
| June to August, 99th percentile | 0.61 | 1.02 | 0.36 |
| **Montréal** | | | |
| December to February, mean | 4.39 | 0.28 | 0.30 |
| December to February, 1st percentile | 6.12 | 1.86 | 0.21 |

In summer, the monthly shift makes the 99th percentile worse, because TGW's error is smaller in the hottest hours than on
average.

### Warming

The same script compares a future simulation's warming before and after the correction. For TGW's hottest scenario (2021
to 2059 less 1981 to 2019), the seasonal means agree within 0.01 °C in every zone. The 1st and 99th percentiles agree
within 0.24 °C.

### Station data

`scripts/check_reference.jl` compares daily temperatures with NOAA's nClimGrid-Daily, a grid interpolated from station
observations. A day's temperature is the mean of its highest and lowest. The table covers New York's zones in 2010 to
2019, with counties weighted by population:

| Mean difference from nClimGrid-Daily (°C) | December to February | July and August |
|---|---|---|
| TGW | -4.5 to -2.4 | -2.1 to +0.1 |
| ERA5 | within 0.5, but -1.0 in New York City | -0.4 to +0.9 |
| TGW, corrected | within 0.4, but -1.1 in New York City | -0.6 to +0.9 |

With the counties weighted by area, as in TGW's zone averages, TGW's differences are -4.5 to -1.8 °C in winter and -1.8
to +0.5 °C in summer.

### Another implementation

xsdba, a Python package, has the same method. The two were compared at 11:00 UTC for zones A and J and Ontario. The means
agree within 0.01 °C. Single hours differ by 0.23 to 0.36 °C (root mean square) and by up to 3 °C.

Most of the difference comes from one choice. By default, xsdba ranks a value among the same calendar day's values in all
years (39 for TGW). These scripts rank it among all values of the 31-day window. When xsdba's correction is applied with
ranks from the window, the root-mean-square difference is 0.02 °C.

## Limits

- The corrected temperatures keep ERA5's own errors, such as the 1 °C by which it is too cold in New York City's winters.
- The correction of the most extreme hours is less certain. Values beyond the 0.5th and 99.5th percentiles take the
  correction at those percentiles.
- On the coldest tenth of nClimGrid-Daily's winter days, ERA5 differs from it by -1.4 to +1.4 °C, depending on the zone,
  and corrected TGW by -0.8 to +1.8 °C. TGW's coldest days are not always the observed ones, which makes it look warmer
  in this comparison. We didn't separate this effect from a real warm error on cold days.
- The correction at each rank comes from the past. The scripts assume that the product's error at that rank is the same in
  a warmer climate.
- Each zone is corrected separately, so the correlation between zones comes from the product. For TGW it stays close to
  ERA5's: hourly winter temperatures in the Capital zone (F) and New York City (J) have a correlation of 0.92 in ERA5,
  and 0.89 in TGW before and after the correction (2001 to 2019).
- Other variables are not adjusted to the new temperatures. Relative humidity computed from the product's specific
  humidity and the corrected temperature would differ from the product's own.

## Related software

- [xsdba](https://github.com/Ouranosinc/xsdba) (Python) has quantile delta mapping. For the comparison above it was given
  one hour of the day at a time.
- [ClimateTools.jl](https://github.com/JuliaClimate/ClimateTools.jl) (Julia) has several bias corrections, among them
  quantile mapping by day of the year with the trend removed first. As of version 0.27 (July 2026), it has no quantile
  delta mapping and doesn't treat the hours of the day separately.
