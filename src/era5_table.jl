# The ERA5 table that the scripts use as the reference unless they are given another: hourly temperatures of the zones
# in data/places.csv, 1979 to June 2026, published on Zenodo. scripts/extract_era5.jl makes such a table.
using Downloads, SHA

const ERA5_TABLE = (url="https://zenodo.org/records/25615925/files/era5_zones_1979_2026.parquet?download=1",
                    sha256="68dddef835bd1ce08f8e1861b67c0d00e9c39217d0269793893ad930c59b49af")

"""
    era5_table(folder=<repository>/output; url, sha256) -> path

The path of the published ERA5 table in `folder`. The first call downloads it. A file whose SHA-256 checksum isn't the
published one is an error, so that a changed or incomplete file is never used.
"""
function era5_table(folder=joinpath(@__DIR__, "..", "output"); url=ERA5_TABLE.url, sha256=ERA5_TABLE.sha256)
    checksum(file) = bytes2hex(open(SHA.sha256, file))
    path = normpath(joinpath(folder, basename(first(split(url, '?')))))
    if !isfile(path)
        println("downloading the ERA5 table to $path")
        mkpath(folder)
        new = Downloads.download(url, tempname(folder))
        checksum(new) == sha256 || (rm(new); error("$url is not the published ERA5 table: its checksum differs"))
        mv(new, path)
    end
    checksum(path) == sha256 || error("$path is not the published ERA5 table: delete it, or give --reference")
    return path
end
