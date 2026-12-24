# Extracts ERA5's hourly 2 m temperature as weighted means over sets of places (src/era5.jl).
#
# Usage, from the repository root:
#   julia +1.12 -p 6 --project=. scripts/extract_era5.jl <places.csv> <first year> <last year> <table>
#
# <places.csv> has a row per place, with columns zone, lat, lon (degrees, east positive) and weight, such as a county's
# population. Other columns are ignored. A zone's temperature is the weighted mean over its places of the nearest ERA5
# land cell (0.25 degrees; a cell that is at least half land). The script stops if a place is more than 100 km from a
# land cell.
#
# The table is a .csv, .parquet or .arrow file with a column time (UTC) and one per zone (deg C), for the hours of the
# years asked for that ERA5 has. ERA5's values are instantaneous at each hour. -p sets how many months are read at once.
using Distributed, Downloads
include(joinpath(@__DIR__, "..", "src", "tables.jl"))
include(joinpath(@__DIR__, "..", "src", "era5.jl"))
nprocs() > 1 && @everywhere workers() include($(joinpath(@__DIR__, "..", "src", "era5.jl")))

available(month) = Downloads.request("$ERA5_FILES/$(era5_file(month))"; method="HEAD", throw=false).status == 200

function main(args)
    length(args) == 4 || error("usage: extract_era5.jl <places.csv> <first year> <last year> <table>")
    places, out = CSV.read(args[1], DataFrame; types=Dict(:zone => String)), args[4]
    lowercase(splitext(out)[2]) in (".csv", ".parquet", ".arrow") ||
        error("$out: expected a .csv, .parquet or .arrow file")
    first_year, last_year = parse.(Int, args[2:3])
    months = collect(Date(first_year):Month(1):min(Date(last_year, 12), firstdayofmonth(today())))
    while !isempty(months) && !available(last(months))
        pop!(months)
    end
    isempty(months) && error("ERA5 has no month of $first_year to $last_year")

    grid = open_era5(ERA5_LAND)
    cells = zone_cells(places, grid["longitude"][:], grid["latitude"][:], grid["LSM"][:, :, 1])
    close(grid)
    zones = sort(unique(cells.zone))
    println("$(nrow(cells)) places in $(length(zones)) zones, $(nrow(unique(cells[:, [:j, :i]]))) cells; " *
            "the farthest cell is $(round(Int, maximum(cells.km))) km from its place")
    tables = DataFrame[]
    for y in unique(year.(months))
        this_year = filter(m -> year(m) == y, months)
        append!(tables, pmap(m -> era5_month(m, cells, zones), this_year; retry_delays=[5, 30]))
        println(y)
    end
    table = reduce(vcat, tables)
    issorted(table.time; lt=<=) && all(==(Hour(1)), diff(table.time)) || error("the hours are not consecutive")
    mkpath(dirname(abspath(out)))
    write_table(out, table)
    println("$(nrow(table)) hours, $(first(table.time)) to $(last(table.time)) UTC, in $out")
end

main(ARGS)
