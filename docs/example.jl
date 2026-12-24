# # Correcting TGW's temperatures in New York
#
# This example corrects a climate product to ERA5 and checks the result. The product is the Thermodynamic Global Warming
# (TGW) simulations, averaged over New York's 11 load zones: a simulation of 1980 to 2019, and a future simulation of
# 2020 to 2059 with strong warming (`rcp85hotter`).
#
# The steps are the same for any other product. Only the tables change.
#
# `docs/make_example.jl` runs this example and writes the notebook. The comments at its top give the commands.
#
# ## Get the data
#
# Three tables are needed. Run these commands from the repository's root. They download TGW's uncorrected
# temperatures (71 MB) and extract ERA5 for the zones:
#
# ```
# mkdir -p output/example
# cd output/example
# curl -LO https://github.com/acorn-model/NYLoadModel.jl/releases/download/inputs-2026-12-18b/ny_temperature_historical_1980_2019.tar.gz
# curl -LO https://github.com/acorn-model/NYLoadModel.jl/releases/download/inputs-2026-12-18b/ny_temperature_rcp85hotter_2020_2059.tar.gz
# tar -xzf ny_temperature_historical_1980_2019.tar.gz
# tar -xzf ny_temperature_rcp85hotter_2020_2059.tar.gz
# cd ../..
# julia +1.12 -p 6 --project=. scripts/extract_era5.jl data/places.csv 1981 2019 output/example/era5.arrow
# ```
#
# ## Read the tables
#
# The repository's functions are in two files. Each table has a column `time` in UTC and a column of temperatures in °C
# for each zone.

import Pkg
const ROOT = normpath(joinpath(@__DIR__, ".."))
Pkg.activate(joinpath(ROOT, "docs"); io=devnull)
Pkg.instantiate(; io=devnull)

using CairoMakie, DataFrames, Dates, Statistics
include(joinpath(ROOT, "src", "quantile_delta_mapping.jl"))
include(joinpath(ROOT, "src", "tables.jl"))

folder = joinpath(ROOT, "output", "example")
era5 = read_table(joinpath(folder, "era5.arrow"))
historical = read_table(joinpath(folder, "zonal_T2C_historical_1980_2019.csv"))
future = read_table(joinpath(folder, "zonal_T2C_rcp85hotter_2020_2059.csv"))
first(historical, 3)

# ## How far off is the product?
#
# The table below compares the hourly temperatures of 1981 to 2019. It gives TGW's error against ERA5, in °C, in the
# mean and in the 1st and 99th percentiles.

zones = string.('A':'K')
winter(t) = month.(t) .∈ Ref((12, 1, 2))
summer(t) = month.(t) .∈ Ref((6, 7, 8))
within(t, years) = year.(t) .∈ Ref(years)

"The error of `table` against ERA5 in each zone: in the season's mean and 1st and 99th percentiles, over `years`"
function errors(table, season, years)
    a = table[season(table.time) .& within(table.time, years), :]
    b = era5[season(era5.time) .& within(era5.time, years), :]
    return DataFrame(zone=zones,
                     mean=[round(mean(a[!, z]) - mean(b[!, z]); digits=1) for z in zones],
                     p01=[round(quantile(a[!, z], 0.01) - quantile(b[!, z], 0.01); digits=1) for z in zones],
                     p99=[round(quantile(a[!, z], 0.99) - quantile(b[!, z], 0.99); digits=1) for z in zones])
end

errors(historical, winter, 1981:2019)

# TGW is too cold in every zone, and the error is largest in the coldest hours. In summer the mean error is smaller, and
# the hottest hours are too warm in zones B, I, J and K:

errors(historical, summer, 1981:2019)

# ## Fit the correction
#
# To test the correction, fit it to 1981 to 2000 only. The later years then show how well it works in years that it
# wasn't fitted to.

test_fit = fit_correction(era5, historical; years=1981:2000);

# The correction has a value for each probability, day of the year, hour of the day and zone. The plot shows it for the
# Capital zone (F) at 11:00 UTC, which is 6:00 Eastern Standard Time.

colors = Makie.wong_colors()
zone_f = findfirst(==("F"), test_fit.columns)
hour_11 = findfirst(==(11), test_fit.hours)
fig = Figure(size=(620, 420))
ax = Axis(fig[1, 1]; xlabel="Probability in the product's own distribution", ylabel="Correction (°C)",
          title="Correction in zone F at 6:00 EST")
for (name, day, color, style) in (("15 January", 15, colors[1], :solid), ("15 April", 105, colors[3], :dash),
                                  ("15 July", 196, colors[6], :dot))
    lines!(ax, test_fit.probabilities, test_fit.delta[:, day, hour_11, zone_f]; label=name, color, linestyle=style,
           linewidth=2.5)
end
Legend(fig[2, 1], ax; orientation=:horizontal, framevisible=false)
fig

# At this hour, TGW is about 4 °C too cold in January over most of the range, and less on the mildest mornings. In April
# and July, the correction is largest on the coldest mornings. The ends of the curves rest on few values, so they are
# less certain.

# ## Apply it and test it
#
# `correct` adds the correction to a table. These are the errors that remain in 2001 to 2019, first in winter and then
# in summer:

tested = correct(test_fit, historical)
errors(tested, winter, 2001:2019)

#-

errors(tested, summer, 2001:2019)

# The corrected distribution is close to ERA5's:

fig = Figure(size=(860, 360))
for (k, (zone, name)) in enumerate((("F", "Capital (F)"), ("J", "New York City (J)")))
    ax = Axis(fig[1, k]; title="$name, December to February, 2001–2019", xlabel="Hourly temperature (°C)",
              ylabel=k == 1 ? "Share of hours per °C" : "", limits=(-35, 20, 0, nothing), titlesize=13)
    for (table, label, color, style) in ((era5, "ERA5", :black, :solid), (historical, "TGW", colors[6], :dash),
                                         (tested, "TGW, corrected", colors[1], :solid))
        x = table[winter(table.time) .& within(table.time, 2001:2019), zone]
        edges = -40:1:25
        share = [count(e .<= x .< e + 1) for e in edges] ./ length(x)
        lines!(ax, edges .+ 0.5, share; label, color, linestyle=style, linewidth=2.5)
    end
    k == 1 && axislegend(ax; position=:lt, framevisible=false)
end
fig

# ## Correct both simulations
#
# For use, fit the correction to all the years. The future simulation is corrected in blocks of about 20 years, which
# keeps the warming within it.

correction = fit_correction(era5, historical; years=1981:2019)
historical_corrected = correct(correction, historical)
future_corrected = correct(correction, future; block_years=20);

# The correction should not change the product's own warming. The table compares the change from 1981–2019 to 2021–2059
# before and after the correction, in °C:

function warming(past, future, season)
    a, b = season(past.time) .& within(past.time, 1981:2019), season(future.time) .& within(future.time, 2021:2059)
    return [mean(future[b, z]) - mean(past[a, z]) for z in zones]
end
DataFrame(zone=zones,
          winter_TGW=round.(warming(historical, future, winter); digits=2),
          winter_corrected=round.(warming(historical_corrected, future_corrected, winter); digits=2),
          summer_TGW=round.(warming(historical, future, summer); digits=2),
          summer_corrected=round.(warming(historical_corrected, future_corrected, summer); digits=2))

# The annual means show the same. The corrected series is warmer than TGW's by about the same amount in each year, and
# in the past it follows ERA5's.

"The mean temperature of each full year"
function annual(table, zone)
    means = combine(groupby(DataFrame(year=year.(table.time), x=table[!, zone]), :year), :x => mean => :x, nrow => :n)
    return means[means.n .> 8700, :]
end
fig = Figure(size=(760, 400))
ax = Axis(fig[1, 1]; title="Annual mean temperature in New York City (J)", xlabel="Year", ylabel="Temperature (°C)")
for (tables, label, color, style) in (((historical, future), "TGW", colors[6], :dash),
                                      ((historical_corrected, future_corrected), "TGW, corrected", colors[1], :solid))
    for (k, table) in enumerate(tables)
        a = annual(table, "J")
        lines!(ax, a.year, a.x; label=k == 1 ? label : nothing, color, linestyle=style, linewidth=2)
    end
end
a = annual(era5[within(era5.time, 1981:2019), :], "J")
lines!(ax, a.year, a.x; label="ERA5", color=:black, linewidth=2)
Legend(fig[2, 1], ax; orientation=:horizontal, framevisible=false)
fig

# ## A cold week
#
# The plot shows the coldest week of 2001 to 2018 in New York City in TGW's historical simulation. That simulation
# follows the observed weather, so ERA5 can show the same week. TGW's nights are much too cold here, and the correction
# raises them more than the days.

starts = findall(within(historical.time, 2001:2018) .& winter(historical.time) .& (hour.(historical.time) .== 5))
start = starts[argmin([mean(historical[i:(i + 167), "J"]) for i in starts])]
week = start:(start + 167)
fig = Figure(size=(760, 400))
ax = Axis(fig[1, 1]; title="New York City (J), week from $(Date(historical.time[start]))", xlabel="Day",
          ylabel="Temperature (°C)", xticks=0:7)
days = (0:167) ./ 24
observed = era5[findall(in(historical.time[week]), era5.time), "J"]
lines!(ax, days, observed; label="ERA5", color=:black, linewidth=2)
lines!(ax, days, historical[week, "J"]; label="TGW", color=colors[6], linestyle=:dash, linewidth=2)
lines!(ax, days, historical_corrected[week, "J"]; label="TGW, corrected", color=colors[1], linewidth=2)
Legend(fig[2, 1], ax; orientation=:horizontal, framevisible=false)
fig

# ## Write the corrected tables
#
# `write_table` picks the format from the file's extension.

mkpath(joinpath(folder, "corrected"))
write_table(joinpath(folder, "corrected", "historical.csv"), historical_corrected)
write_table(joinpath(folder, "corrected", "rcp85hotter.csv"), future_corrected);

# `scripts/correct.jl` does the same from the command line. The [guide](../docs/guide.md) describes its options, and
# [Method](../docs/method.md) gives the reasons for the settings, the tests on all 41 zones and the limits.
#
# The plots contain modified Copernicus Climate Change Service information (ERA5, CC BY 4.0) and data from TGW (Jones
# et al. 2022, CC BY 4.0, https://doi.org/10.57931/1885756).
