# Writes data/places.csv, the places over which extract_era5.jl averages ERA5: a column zone, the place's name, lat, lon
# and weight.
#
# Usage, from the repository root:
#   julia +1.12 --project=. scripts/make_places.jl <CenPop2010_Mean_CO36.txt> <county_buses.csv> <neighbor_weights.csv>
#
# - New York's zones A-K: the population centers and populations of New York's counties (Census Bureau, 2010 centers of
#   population, https://www2.census.gov/geo/docs/reference/cenpop2010/county/CenPop2010_Mean_CO36.txt), in the zone or
#   zones that NYLoadModel.jl's src/data/county_buses.csv puts each county in, with its share of the county's load as
#   the share of its population;
# - the neighbors' 29 zones (ISO-NE's load zones, Ontario and PJM's transmission zones): the places and population
#   weights of NYLoadModel.jl's src/data/neighbor_weights.csv;
# - montreal_trudeau: Montréal-Trudeau airport.
using CSV, DataFrames

function main(census, county_buses, neighbor_weights)
    counties = CSV.read(census, DataFrame; types=Dict(:LATITUDE => Float64, :LONGITUDE => Float64))
    shares = combine(groupby(CSV.read(county_buses, DataFrame), [:county, :zone]), :weight => sum => :share)
    ny = innerjoin(shares, counties; on=:county => :COUNAME)
    nrow(ny) == nrow(shares) || error("a county of $county_buses isn't in $census")
    all(≈(1), combine(groupby(ny, :county), :share => sum => :s).s) || error("a county's shares don't add up to 1")
    sort!(ny, [:zone, :county])
    ny = DataFrame(zone=ny.zone, name=ny.county, lat=ny.LATITUDE, lon=ny.LONGITUDE,
                   weight=round.(ny.POPULATION .* ny.share; digits=1))
    neighbors = CSV.read(neighbor_weights, DataFrame)[:, [:zone, :name, :lat, :lon, :weight]]
    montreal = DataFrame(zone="montreal_trudeau", name="Montréal-Trudeau airport", lat=45.467, lon=-73.75, weight=1.0)
    places = vcat(ny, neighbors, montreal)
    CSV.write(joinpath(@__DIR__, "..", "data", "places.csv"), places)
    println("$(nrow(places)) places in $(length(unique(places.zone))) zones")
end

main(ARGS...)
