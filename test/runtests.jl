using DataFrames, Dates, Random, Statistics, Test

include(joinpath(@__DIR__, "..", "src", "quantile_delta_mapping.jl"))
include(joinpath(@__DIR__, "..", "src", "era5.jl"))
include(joinpath(@__DIR__, "..", "src", "era5_table.jl"))

hours(a, b) = collect(DateTime(a):Hour(1):DateTime(b + 1) - Hour(1))
"A made-up temperature: a yearly and a daily cycle, and noise whose spread is larger in winter."
function weather(rng, t; shift=0.0, spread=1.0)
    s = cos.(2pi .* (dayofyear.(t) .- 20) ./ 365.25)
    return 10 .- 12 .* s .- 3 .* cos.(2pi .* (hour.(t) .- 8) ./ 24) .+ shift .+ spread .* (4 .+ 2 .* s) .* randn(rng, length(t))
end
rng = Xoshiro(1)
t = hours(1981, 1996)
ref = DataFrame(time=t, A=weather(rng, t), B=weather(rng, t))
# The product's own weather, not the reference's: colder in winter, with too wide a spread
cold(t) = -2 .- 2 .* cos.(2pi .* (dayofyear.(t) .- 20) ./ 365.25)
his = DataFrame(time=t, A=weather(rng, t; spread=1.3) .+ cold(t), B=weather(rng, t; shift=1.5))
c = fit_correction(ref, his)
z = correct(c, his)

@testset "the corrected distribution is the reference's" begin
    for (months, h) in (((12, 1, 2), 6), ((6, 7, 8), 18)), col in ("A", "B")
        k = [month(x) in months && hour(x) == h for x in t]
        for p in (0.01, 0.1, 0.5, 0.9, 0.99)
            # sampling noise is larger in the tails
            @test quantile(z[k, col], p) ≈ quantile(ref[k, col], p) atol = (p in (0.01, 0.99) ? 1.0 : 0.2)
        end
        @test abs(quantile(his[k, "A"], 0.01) - quantile(ref[k, "A"], 0.01)) > 1
    end
end

@testset "a uniform warming is kept exactly" begin
    warm = DataFrame(time=t .+ Year(40), A=his.A .+ 3, B=his.B .+ 3)
    keep = [!(month(x) == 2 && day(x) == 29) for x in t]    # 40 years on has the same leap years
    w = correct(c, warm)
    @test w.A[keep] .- z.A[keep] ≈ fill(3.0, count(keep)) atol = 1e-9
end

@testset "a change of spread is kept" begin
    # Twice the distance from the median at every rank: the corrected quantiles must change by what the product's do
    k = [month(x) == 1 && hour(x) == 6 for x in t]
    m = median(his.A[k])
    wide = copy(his)
    wide.A[k] = m .+ 1.5 .* (his.A[k] .- m)
    w = correct(c, wide)
    mid = [month(x) == 1 && 16 <= day(x) <= 16 && hour(x) == 6 for x in t]
    @test (w.A[mid] .- z.A[mid]) ≈ (wide.A[mid] .- his.A[mid]) atol = 0.6
end

@testset "daily series, held-out years and blocks" begin
    daily(x) = combine(groupby(transform(x, :time => ByRow(s -> DateTime(Date(s))) => :time), :time), [:A, :B] .=> mean .=> [:A, :B])
    dr, dh = daily(ref), daily(his)
    dz = correct(fit_correction(dr, dh), dh)
    k = month.(dr.time) .== 1
    @test mean(dz.A[k]) ≈ mean(dr.A[k]) atol = 0.1
    held = correct(fit_correction(ref, his; years=1981:1988), his)
    late = year.(t) .> 1988 .&& month.(t) .== 1
    @test abs(mean(held.A[late]) - mean(ref.A[late])) < 0.4 < abs(mean(his.A[late]) - mean(ref.A[late]))
    b = correct(c, his; block_years=8)
    @test abs(mean(b.A) - mean(ref.A)) < 0.1
    # one hour of a 17th year goes to the last block: it isn't ranked by itself
    extra = correct(c, vcat(his, DataFrame(time=[DateTime(1997)], A=[his.A[1]], B=[his.B[1]])); block_years=8)
    @test nrow(extra) == nrow(his) + 1 && extra.A[1:1000] ≈ b.A[1:1000]
end

@testset "blocks keep the warming within a simulation" begin
    # the product's spread is too wide, so without blocks the correction shrinks its trend
    trend = 0.15 .* (year.(t) .- 1981)
    warm = DataFrame(time=t, A=his.A .+ trend, B=his.B .+ trend)
    late, early = year.(t) .> 1988, year.(t) .<= 1988
    change(x) = mean(x.A[late]) - mean(x.A[early])
    @test abs(change(correct(c, warm; block_years=8)) - change(warm)) < 0.05
    @test abs(change(correct(c, warm)) - change(warm)) > 0.1
end

@testset "inputs it refuses" begin
    @test_throws "lacks B" fit_correction(ref[!, [:time, :A]], his)
    bad = copy(his); bad.A[5] = NaN
    @test_throws "non-finite" correct(c, bad)
    @test_throws "repeats" fit_correction(ref, vcat(his, his[1:1, :]))
    @test_throws "no full year" fit_correction(ref, transform(his, :time => ByRow(x -> x + Year(40)) => :time))
    odd = his[hour.(t) .% 3 .== 0, :]
    @test_throws "hours" correct(c, odd)
end

@testset "zone means of a gridded field" begin
    lon, lat = collect(0:0.25:359.75), collect(90:-0.25:-90)
    land = zeros(length(lon), length(lat))
    at(x, y) = (findfirst(==(mod(x, 360)), lon), findfirst(==(y), lat))
    foreach(p -> land[at(p...)...] = 1, [(-74, 41), (-73.5, 41), (-0.25, 51.5), (-70, 45)])
    places = DataFrame(zone=["A", "A", "B", "C"], lat=[41.05, 41.05, 51.5, 45], lon=[-74.1, -73.45, 0.1, -70],
                       weight=[1, 3, 5, 2])
    cells = zone_cells(places, lon, lat, land)
    @test collect(zip(cells.j, cells.i)) == [at(-74, 41), at(-73.5, 41), at(-0.25, 51.5), at(-70, 45)]
    @test cells.share == [0.25, 0.75, 1, 1]
    @test cells.km[4] == 0 && 20 < cells.km[3] < 30     # 0.35 degrees of longitude at 51.5 N, across the meridian

    kelvin = [273.15 + j / 100 + i / 10 + h for j in eachindex(lon), i in eachindex(lat), h in 1:3]
    value(c, h) = c.j / 100 + c.i / 10 + h
    direct = [sum(c.share * value(c, h) for c in eachrow(cells) if c.zone == z) for h in 1:3, z in ["A", "B", "C"]]
    # the size of the stored blocks decides how the field is read, not the result
    for block in ((284, 142), (100, 7), (1440, 721))
        @test zone_means(kelvin, cells, ["A", "B", "C"], block) ≈ direct
    end
    @test_throws "rows 2" zone_cells(DataFrame(zone="A", lat=[41, 30], lon=[-74, -40], weight=1), lon, lat, land)
end

@testset "names of ERA5's files" begin
    @test endswith(era5_file(Date(2024, 2)), "202402/e5.oper.an.sfc.128_167_2t.ll025sc.2024020100_2024022923.nc")
end

@testset "the published table is downloaded once and verified" begin
    mktempdir() do folder
        source = joinpath(folder, "table.csv")
        write(source, "time,A\n2019-01-01 00:00:00,1.5\n")
        url, sum = "file://$source?download=1", bytes2hex(open(SHA.sha256, source))
        out = joinpath(folder, "output")
        path = era5_table(out; url, sha256=sum)
        @test basename(path) == "table.csv" && read(path) == read(source)
        rm(source)
        @test era5_table(out; url, sha256=sum) == path      # from the folder, not the address
        write(path, "changed")
        @test_throws "is not the published ERA5 table" era5_table(out; url, sha256=sum)
        write(source, "another file")
        @test_throws "checksum differs" era5_table(joinpath(folder, "other"); url, sha256=sum)
        @test isempty(readdir(joinpath(folder, "other")))
    end
end
