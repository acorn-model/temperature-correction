# Compares the reference, and any product, with NOAA's nClimGrid-Daily over New York's zones.
#
# Usage, from the repository root:
#   julia +1.12 --project=. scripts/check_reference.jl <first year> <last year> <cache folder> <reference file> \
#       [<product file> ...]
#
# nClimGrid-Daily's county averages rest on weather stations and are downloaded to the cache folder (public, no account:
# bucket noaa-nclimgrid-daily-pds, EpiNOAA/v1-0-0, one file of about 1.6 MB per month). A zone's temperature is the
# weighted mean of its counties' (data/places.csv). Both are compared as the mean of a day's highest and lowest
# temperature, the day ending at 7 a.m. Eastern Standard Time (12:00 UTC), as at most of the cooperative stations.
# Prints, for each zone, the mean difference in December-February, on the coldest tenth of those days, and in
# July-August, and the correlation of the daily values in December-February.
using Downloads, Printf, Statistics
include(joinpath(@__DIR__, "..", "src", "tables.jl"))

const URL = "https://noaa-nclimgrid-daily-pds.s3.amazonaws.com/EpiNOAA/v1-0-0/parquet/cty"
const MONTHS = (1, 2, 7, 8, 12)

"The mean of each day's highest and lowest temperature by county in New York, from the months in the cache folder"
function station_temperatures(years, cache)
    mkpath(cache)
    months = DataFrame[]
    for y in years, m in MONTHS
        name = "$(y)$(lpad(m, 2, '0')).parquet"
        file = joinpath(cache, name)
        isfile(file) || Downloads.download("$URL/YEAR=$y/STATUS=scaled/$name", file)
        t = DataFrame(Parquet2.Dataset(file); copycols=true)
        # every month's file has rows for 31 days; those after the month's end have no date
        t = t[isequal.(t.postal_code, "NY") .&& .!ismissing.(t.date), :]
        county = strip.(replace.(t.region_name, "NY: " => "", " County" => ""))
        push!(months, DataFrame(date=Date.(t.date), county=county,
                                x=(parse.(Float64, t.tmax) .+ parse.(Float64, t.tmin)) ./ 2))
    end
    return unstack(reduce(vcat, months), :date, :county, :x)
end

"The mean of the highest and lowest hourly value of each day with 24 values, the day ending at 12:00 UTC"
function midrange(time, x)
    days = groupby(DataFrame(date=Date.(time .- Hour(12)) .+ Day(1), x=Float64.(x)), :date)
    d = combine(days, :x => length => :hours, :x => (v -> (maximum(v) + minimum(v)) / 2) => :x)
    return d[d.hours .== 24, [:date, :x]]
end

function main(args)
    length(args) >= 4 || error("usage: check_reference.jl <first year> <last year> <cache folder> <reference file> " *
                               "[<product file> ...]")
    first_year, last_year = parse.(Int, args[1:2])
    counties = station_temperatures(first_year:last_year, args[3])
    places = CSV.read(joinpath(@__DIR__, "..", "data", "places.csv"), DataFrame)
    tables = [file => read_table(file) for file in args[4:end]]
    for zone in string.('A':'K')
        p = places[places.zone .== zone, :]
        absent = setdiff(p.name, names(counties))
        isempty(absent) || error("nClimGrid-Daily has no county $(join(absent, ", "))")
        observed = DataFrame(date=counties.date, o=Matrix(counties[:, p.name]) * p.weight ./ sum(p.weight))
        for (file, t) in tables
            d = dropmissing(innerjoin(observed, midrange(t.time, t[!, zone]); on=:date))
            winter, summer = d[in.(month.(d.date), Ref((12, 1, 2))), :], d[in.(month.(d.date), Ref((7, 8))), :]
            cold = winter[winter.o .<= quantile(winter.o, 0.1), :]
            @printf("%s %s: Dec-Feb %+.1f, coldest tenth %+.1f, Jul-Aug %+.1f °C, r %.3f\n", zone, file,
                    mean(winter.x .- winter.o), mean(cold.x .- cold.o), mean(summer.x .- summer.o),
                    cor(winter.x, winter.o))
        end
    end
end

main(ARGS)
