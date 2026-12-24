# Averages of ERA5's hourly 2 m temperature over sets of places, from the copy of ERA5 that NSF NCAR keeps on AWS
# (bucket nsf-ncar-era5, https://doi.org/10.5065/BH6N-5N20; public, no account). It has one NetCDF file per month for
# the whole globe, on a grid of 0.25 degrees. Only the parts of a file that hold the places are downloaded.
using DataFrames, Dates, NCDatasets, NetworkOptions

const ERA5_FILES = "https://nsf-ncar-era5.s3.amazonaws.com"
const ERA5_LAND = "e5.oper.invariant/197901/e5.oper.invariant.128_172_lsm.ll025sc.1979010100_1979010100.nc"
const LAND, MAX_KM = 0.5, 100.0         # a land cell is at least half land, and at most this far from its place

"The path of the file with the 2 m temperature of a month"
function era5_file(month)
    day(d) = Dates.format(d, "yyyymmdd")
    return "e5.oper.an.sfc/$(Dates.format(month, "yyyymm"))/e5.oper.an.sfc.128_167_2t.ll025sc." *
           "$(day(firstdayofmonth(month)))00_$(day(lastdayofmonth(month)))23.nc"
end

"Open one of the files. NetCDF needs to be told where Julia keeps the certificates for https."
function open_era5(path)
    NCDatasets.nc_rc_set("HTTP.SSL.CAINFO", NetworkOptions.ca_roots_path())
    return NCDataset("$ERA5_FILES/$path#mode=bytes")
end

"The land cell nearest to latitude y and longitude x: its distance in km, and its longitude and latitude indices"
function nearest_land(lon, lat, land, y, x)
    east(a) = mod(a - x + 180, 360) - 180       # degrees east of the place, across the date line too
    j0, i0 = argmin(abs.(east.(lon))), argmin(abs.(lat .- y))
    best = (Inf, 0, 0)
    for i in max(i0 - 5, 1):min(i0 + 5, length(lat)), j in mod1.(j0-6:j0+6, length(lon))
        land[j, i] >= LAND && (best = min(best, (111.2 * hypot(lat[i] - y, east(lon[j]) * cosd(y)), j, i)))
    end
    return best
end

"""
A table with a row per place: its zone, the longitude and latitude indices j and i of its cell, the distance km to the
cell, and its share of the zone's weight. `places` has the columns zone, lat, lon and weight.
"""
function zone_cells(places, lon, lat, land)
    cells = [nearest_land(lon, lat, land, p.lat, p.lon) for p in eachrow(places)]
    far = findall(c -> c[1] > MAX_KM, cells)
    isempty(far) || error("no land cell within $MAX_KM km of the places in rows $(join(far, ", "))")
    t = DataFrame(zone=string.(places.zone), km=first.(cells), j=getindex.(cells, 2), i=getindex.(cells, 3),
                  share=Float64.(places.weight))
    return transform!(groupby(t, :zone), :share => (w -> w ./ sum(w)) => :share)
end

"""
The weighted mean temperature (deg C) of each zone in each hour, from `values` (longitude, latitude, time) in kelvin.
`block` is the number of longitudes and latitudes that the file stores together. Each stored block that has places in
it is read once.
"""
function zone_means(values, cells, zones, block)
    means = zeros(size(values, 3), length(zones))
    stored_in(j, i) = ((j, i) .- 1) .÷ block
    for part in groupby(transform(cells, [:j, :i] => ByRow(stored_in) => :part), :part)
        js, is = UnitRange(extrema(part.j)...), UnitRange(extrema(part.i)...)
        kelvin = values[js, is, :]
        for c in eachrow(part)
            celsius = kelvin[c.j-first(js)+1, c.i-first(is)+1, :] .- 273.15
            means[:, findfirst(==(c.zone), zones)] .+= c.share .* celsius
        end
    end
    return means
end

"The zones' temperatures in a month, as a table with the column time (UTC) and one column per zone"
function era5_month(month, cells, zones)
    ds = open_era5(era5_file(month))
    try
        kelvin = ds["VAR_2T"]
        t = DataFrame(zone_means(kelvin, cells, zones, Tuple(NCDatasets.chunking(kelvin)[2][1:2])), zones)
        all(c -> all(isfinite, c), eachcol(t)) || error("ERA5 has hours without a value in $month")
        return insertcols!(t, 1, :time => DateTime.(ds["time"][:]))
    finally
        close(ds)
    end
end
