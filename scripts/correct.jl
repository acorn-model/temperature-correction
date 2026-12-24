# Corrects a climate product's hourly or daily temperatures to a reference such as ERA5 (src/quantile_delta_mapping.jl).
#
# Usage, from the repository root:
#   julia +1.12 -t 4 --project=. scripts/correct.jl --historical <file> --out <folder> [--reference <file>] \
#       [--years 1981-2019] [--half-window 15] [--block-years 20] [<simulation file> ...]
#
# Each file is a table with a column time (UTC) and a column of temperatures (deg C) for each place, in a .csv, .parquet
# or .arrow file. The product's files need the same columns as each other, and the reference must have all of them.
# Without --reference, the reference is the published ERA5 table (src/era5_table.jl), which has the zones of
# data/places.csv.
# --historical is the product's simulation of the past, which is compared with the reference over --years (by default
# the years that both have in full). The other files are any simulations of the same product.
#
# Writes to --out a corrected copy of the historical file and of each simulation, with the same name, columns and
# format. The historical file is corrected as a whole and the others in blocks of about --block-years years (0 for no
# blocks), which keeps the warming within a simulation. Prints each season's mean change at each place, averaged over
# the places.
using Arrow, CSV, Parquet2, Printf
include(joinpath(@__DIR__, "..", "src", "quantile_delta_mapping.jl"))
include(joinpath(@__DIR__, "..", "src", "tables.jl"))
include(joinpath(@__DIR__, "..", "src", "era5_table.jl"))

const SEASONS = ["Dec-Feb" => (12, 1, 2), "Mar-May" => (3, 4, 5), "Jun-Aug" => (6, 7, 8), "Sep-Nov" => (9, 10, 11)]

function arguments(args)
    options = Dict("--half-window" => "15", "--block-years" => "20")
    files = String[]
    i = 1
    while i <= length(args)
        if startswith(args[i], "--")
            args[i] in ("--reference", "--historical", "--out", "--years", "--half-window", "--block-years") ||
                error("unknown option $(args[i])")
            i < length(args) || error("$(args[i]) needs a value")
            options[args[i]] = args[i + 1]
            i += 2
        else
            push!(files, args[i])
            i += 1
        end
    end
    absent = filter(o -> !haskey(options, o), ["--historical", "--out"])
    isempty(absent) || error("give $(join(absent, ", ")); see the comments at the top of the script")
    return options, files
end

function main(args)
    o, files = arguments(args)
    out = o["--out"]
    files = [o["--historical"]; files]
    names_out = joinpath.(out, basename.(files))
    allunique(names_out) || error("two files have the same name, so one would replace the other in $out")
    any(isfile(b) && samefile(a, b) for (a, b) in zip(files, names_out)) &&
        error("--out is the folder of the files themselves: choose another")
    years = haskey(o, "--years") ? (:)(parse.(Int, split(o["--years"], "-"))...) : nothing
    blocks = parse(Int, o["--block-years"])
    historical = read_table(o["--historical"])
    reference = read_table(get(era5_table, o, "--reference"))
    c = fit_correction(reference, historical; years, half_window=parse(Int, o["--half-window"]))
    mkpath(out)
    for (k, (file, target)) in enumerate(zip(files, names_out))
        x = k == 1 ? historical : read_table(file)
        z = correct(c, x; block_years=k == 1 || blocks == 0 ? nothing : blocks)
        write_table(target, z)
        change = [mean(mean(z[in.(month.(x.time), Ref(m)), p]) - mean(x[in.(month.(x.time), Ref(m)), p]) for p in c.columns)
                  for (_, m) in SEASONS]
        println(basename(file), ": ", join([@sprintf("%s %+.2f", s, d) for ((s, _), d) in zip(SEASONS, change)], ", "), " °C")
    end
end

main(ARGS)
