# Quantile delta mapping of a climate product's temperature to an observed reference (Cannon, Sobie and Murdock 2015,
# J. Climate 28, 6938-6959, doi:10.1175/JCLI-D-14-00754.1). fit_correction compares the product's historical simulation
# with the reference, and correct applies the result to any simulation of the same product. Neither reads files or needs
# the product's days to match the reference's: only their distributions are compared.
using DataFrames
using Dates
using Statistics

const DAYS = 365
"The probabilities at which the distributions are compared. Outside them the correction is held constant."
const PROBABILITIES = [0.005; 0.01; 0.02; 0.05:0.05:0.95; 0.98; 0.99; 0.995]

"""
A fitted correction: for each column, the reference's quantiles minus the product's at `probabilities`, by day of the
year (1-365) and hour of the day. `half_window` is the number of days on either side of a day whose values make up its
distributions.
"""
struct Correction
    columns::Vector{String}
    probabilities::Vector{Float64}
    hours::Vector{Int}
    half_window::Int
    delta::Array{Float64, 4}     # probability x day x hour x column
end

"The day of a year of 365 days: 29 February counts as 28 February."
day_of_year(t) = dayofyear(t) - (isleapyear(t) && dayofyear(t) >= 60)

"The rows of each day of the year and hour of the day, as a matrix (day x hour) of row numbers, and the hours."
function rows_by_day(time)
    hours = sort!(unique(hour.(time)))
    column = Dict(h => k for (k, h) in enumerate(hours))
    rows = [Int[] for _ in 1:DAYS, _ in hours]
    for (i, t) in enumerate(time)
        push!(rows[day_of_year(t), column[hour(t)]], i)
    end
    return rows, hours
end

"The sorted values of the days within `half_window` of `day`, at one hour of the day."
function window!(buffer, x, rows, day, k, half_window)
    empty!(buffer)
    for d in (day - half_window):(day + half_window), i in rows[mod1(d, DAYS), k]
        push!(buffer, x[i])
    end
    return sort!(buffer)
end

function check(table, columns, name)
    "time" in names(table) || throw(ArgumentError("the $name table has no column time"))
    absent = setdiff(columns, names(table))
    isempty(absent) || throw(ArgumentError("the $name table lacks $(join(absent, ", "))"))
    allunique(table.time) || throw(ArgumentError("the $name table repeats a time"))
    for c in columns
        all(x -> !ismissing(x) && isfinite(x), table[!, c]) ||
            throw(ArgumentError("column $c of the $name table has missing or non-finite values"))
    end
end

"""
    fit_correction(reference, historical; columns, years, half_window=15, probabilities=PROBABILITIES)

The correction from a product's `historical` simulation to the `reference`. Both are tables with a column `time` (UTC)
and a column of temperatures (deg C) for each place. `columns` are the places to correct, by default all of
`historical`'s. `years` are the years whose values are compared, by default those that both tables have in full.

For each day of the year and hour of the day, the two distributions are those of the values at that hour within
`half_window` days, over all of `years`. Series of daily values work too, with one value at the same hour of each day.
"""
function fit_correction(reference::AbstractDataFrame, historical::AbstractDataFrame;
                        columns=setdiff(names(historical), ["time"]), years=nothing, half_window::Integer=15,
                        probabilities=PROBABILITIES)
    columns = String.(collect(columns))
    p = sort(Float64.(probabilities))
    0 < first(p) && last(p) < 1 || throw(ArgumentError("the probabilities must lie between 0 and 1"))
    0 <= half_window <= 90 || throw(ArgumentError("half_window must be between 0 and 90 days"))
    check(reference, columns, "reference")
    check(historical, columns, "historical")
    years === nothing && (years = common_years(reference.time, historical.time))
    isempty(years) && throw(ArgumentError("the two tables have no full year in common"))
    ref = reference[in.(year.(reference.time), Ref(Set(years))), :]
    his = historical[in.(year.(historical.time), Ref(Set(years))), :]
    ref_rows, hours = rows_by_day(ref.time)
    his_rows, his_hours = rows_by_day(his.time)
    hours == his_hours || throw(ArgumentError("the reference has the hours $hours and the product $his_hours"))
    smallest = minimum(length, ref_rows)
    min(smallest, minimum(length, his_rows)) > 0 || throw(ArgumentError("a day of the year has no values in $years"))

    delta = Array{Float64}(undef, length(p), DAYS, length(hours), length(columns))
    Threads.@threads for c in eachindex(columns)
        r, h = Float64.(ref[!, columns[c]]), Float64.(his[!, columns[c]])
        a, b = Float64[], Float64[]
        for k in eachindex(hours), d in 1:DAYS
            window!(a, r, ref_rows, d, k, half_window)
            window!(b, h, his_rows, d, k, half_window)
            for (q, prob) in enumerate(p)
                delta[q, d, k, c] = quantile(a, prob; sorted=true) - quantile(b, prob; sorted=true)
            end
        end
    end
    return Correction(columns, p, hours, half_window, delta)
end

"The years in which both series have the same number of values, and a value on every day of the year."
function common_years(a, b)
    count(t) = (n = Dict{Int, Int}(); foreach(x -> n[year(x)] = get(n, year(x), 0) + 1, t); n)
    na, nb = count(a), count(b)
    return sort!([y for y in keys(na) if get(nb, y, 0) == na[y] && na[y] >= DAYS])
end

"`delta` at the probability `u`, linear between the fitted probabilities and constant outside them."
function interpolate(p, delta, u)
    u <= first(p) && return first(delta)
    u >= last(p) && return last(delta)
    i = searchsortedlast(p, u)
    w = (u - p[i]) / (p[i + 1] - p[i])
    return (1 - w) * delta[i] + w * delta[i + 1]
end

"""
    correct(c::Correction, simulation; block_years=nothing)

A copy of `simulation` (a table like `fit_correction`'s) with the correction added to the columns it was fitted to. Each
value's probability is its rank among the simulation's own values at that hour of the day within the correction's window
of days, so the change of each quantile from the historical simulation is kept.

By default a value is ranked among all of the simulation's years. With `block_years`, it is ranked within consecutive
blocks of about that many years: the years are divided into the nearest whole number of blocks, and the last one takes
any left over. Without blocks, a simulation that warms has its early years ranked low and its late years high, so that
corrections that differ between cold and warm days change its warming.
"""
function correct(c::Correction, simulation::AbstractDataFrame; block_years=nothing)
    check(simulation, c.columns, "simulation")
    out = copy(simulation)
    y = year.(simulation.time)
    n_blocks = block_years === nothing ? 1 : max(1, round(Int, (maximum(y) - minimum(y) + 1) / block_years))
    block = n_blocks == 1 ? ones(Int, length(y)) : min.((y .- minimum(y)) .÷ block_years .+ 1, n_blocks)
    for b in unique(block)
        ids = findall(==(b), block)
        rows, hours = rows_by_day(view(simulation.time, ids))
        hours == c.hours || throw(ArgumentError("the simulation has the hours $hours and the correction $(c.hours)"))
        Threads.@threads for j in eachindex(c.columns)
            x = Float64.(simulation[ids, c.columns[j]])
            z = similar(x)
            buffer = Float64[]
            for k in eachindex(hours), d in 1:DAYS
                isempty(rows[d, k]) && continue
                window!(buffer, x, rows, d, k, c.half_window)
                n = length(buffer)
                delta = view(c.delta, :, d, k, j)
                for i in rows[d, k]
                    # the middle of the value's ranks among n values, on the scale of `quantile` (0 to 1)
                    lo, hi = searchsortedfirst(buffer, x[i]), searchsortedlast(buffer, x[i])
                    u = n == 1 ? 0.5 : ((lo + hi) / 2 - 1) / (n - 1)
                    z[i] = x[i] + interpolate(c.probabilities, delta, u)
                end
            end
            out[ids, c.columns[j]] = z
        end
    end
    return out
end
