# Tests the correction on years it wasn't fitted to, and checks that it keeps the product's warming.
#
# Usage, from the repository root:
#   julia +1.12 -t 4 --project=. scripts/check.jl --historical <file> --simulation <file> \
#       --fit 1981-2000 --test 2001-2019 --out <table.csv> [--reference <file>]
#
# The files are those of scripts/correct.jl. For each place and season, the table gives the errors against the reference
# over the test years: in the mean, and in the 1st and 99th percentiles of the hourly temperatures, of the product as it
# is (raw), of the product less its mean error in each calendar month of the fitting years (shift), and of the product
# corrected by quantile delta mapping (corrected). It then gives the change from the historical simulation to the other
# one, raw and corrected, with the correction fitted to both ranges of years, as correct.jl applies it. Prints the mean
# absolute error over the places and the largest difference between the raw and the corrected change.
using CSV, Printf
include(joinpath(@__DIR__, "..", "src", "quantile_delta_mapping.jl"))
include(joinpath(@__DIR__, "..", "src", "tables.jl"))
include(joinpath(@__DIR__, "..", "src", "era5_table.jl"))

const SEASONS = ["Dec-Feb" => (12, 1, 2), "Mar-May" => (3, 4, 5), "Jun-Aug" => (6, 7, 8), "Sep-Nov" => (9, 10, 11)]
const STATISTICS = ["mean" => mean, "p01" => x -> quantile(x, 0.01), "p99" => x -> quantile(x, 0.99)]

function main(args)
    o = Dict(args[i] => args[i + 1] for i in 1:2:length(args))
    span(s) = (:)(parse.(Int, split(s, "-"))...)
    fit, test = span(o["--fit"]), span(o["--test"])
    reference, historical, simulation = read_table.((get(era5_table, o, "--reference"), o["--historical"], o["--simulation"]))
    places = setdiff(names(historical), ["time"])

    held_out = correct(fit_correction(reference, historical; years=fit), historical)
    observed = leftjoin(historical[:, [:time]], reference[:, ["time"; places]]; on=:time, order=:left)
    full = fit_correction(reference, historical; years=first(fit):last(test))
    past, future = correct(full, historical), correct(full, simulation; block_years=20)
    y, m = year.(historical.time), month.(historical.time)
    y2, m2 = year.(simulation.time), month.(simulation.time)
    whole = y .>= first(fit) .&& y .<= last(test)
    offset = first(y2) - first(y)               # the simulation's years that stand for the same span
    whole2 = y2 .>= first(fit) + offset .&& y2 .<= last(test) + offset

    out = DataFrame(place=String[], season=String[], statistic=String[], raw=Float64[], shift=Float64[],
                    corrected=Float64[], change_raw=Float64[], change_corrected=Float64[])
    for p in places
        x, r, z = historical[!, p], Float64.(observed[!, p]), held_out[!, p]
        monthly = [mean(x[in.(y, Ref(fit)) .&& m .== k]) - mean(r[in.(y, Ref(fit)) .&& m .== k]) for k in 1:12]
        for (season, months) in SEASONS
            k = in.(y, Ref(test)) .&& in.(m, Ref(months))
            a, b = whole .&& in.(m, Ref(months)), whole2 .&& in.(m2, Ref(months))
            for (name, f) in STATISTICS
                push!(out, (p, season, name, f(x[k]) - f(r[k]), f(x[k] .- monthly[m[k]]) - f(r[k]), f(z[k]) - f(r[k]),
                            f(simulation[b, p]) - f(x[a]), f(future[b, p]) - f(past[a, p])))
            end
        end
    end
    foreach(c -> eltype(out[!, c]) <: Real && (out[!, c] = round.(out[!, c]; digits=3)), names(out))
    CSV.write(o["--out"], out)
    println("$(length(places)) places, fitted to $(o["--fit"]) and tested on $(o["--test"]): mean absolute error (°C), and " *
            "the change to $(basename(o["--simulation"])) over all places")
    for g in groupby(out, [:season, :statistic])
        @printf("%s %-4s raw %5.2f  shift %5.2f  corrected %5.2f | mean change raw %5.2f  corrected %5.2f  largest difference %.2f\n",
                g.season[1], g.statistic[1], mean(abs, g.raw), mean(abs, g.shift), mean(abs, g.corrected),
                mean(g.change_raw), mean(g.change_corrected), maximum(abs, g.change_corrected .- g.change_raw))
    end
end

main(ARGS)
