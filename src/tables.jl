# Reading and writing the temperature tables: a column time (UTC) and one column per place
using Arrow, CSV, DataFrames, Dates, Parquet2

const TIME_FORMAT = dateformat"yyyy-mm-dd HH:MM:SS"

function read_table(path)
    kind = lowercase(splitext(path)[2])
    x = kind == ".csv" ? CSV.read(path, DataFrame; dateformat=TIME_FORMAT, types=Dict(:time => DateTime)) :
        kind == ".parquet" ? DataFrame(Parquet2.Dataset(path); copycols=true) :
        kind == ".arrow" ? DataFrame(Arrow.Table(path); copycols=true) :
        error("$path: expected a .csv, .parquet or .arrow file")
    "time" in names(x) || error("$path has no column time")
    x.time = DateTime.(x.time)
    foreach(c -> x[!, c] = disallowmissing(x[!, c]), names(x))
    return x
end

"Write a table to the thousandth of a degree, in the format of the file's extension"
function write_table(path, x)
    kind = lowercase(splitext(path)[2])
    y = copy(x)
    foreach(c -> y[!, c] = kind == ".csv" ? round.(y[!, c]; digits=3) : Float32.(round.(y[!, c]; digits=3)),
            setdiff(names(y), ["time"]))
    kind == ".csv" ? CSV.write(path, y; dateformat=TIME_FORMAT) :
        kind == ".parquet" ? Parquet2.writefile(path, y; compression_codec=:zstd) :
        kind == ".arrow" ? Arrow.write(path, y) : error("$path: expected a .csv, .parquet or .arrow file")
    return path
end
