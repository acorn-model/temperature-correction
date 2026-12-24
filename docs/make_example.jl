# Runs the worked example, docs/example.jl, and writes it with its output to notebooks/example.ipynb, and its plot of
# winter temperatures to docs/assets/winter.png for the README. The example's first section says how to get its data.
# From the repository's root:
#
#     julia +1.12 --project=docs -e 'using Pkg; Pkg.instantiate()'
#     julia +1.12 --project=docs docs/make_example.jl
#
# Run it after changing docs/example.jl, and commit the notebook and the plot with it.
using Base64, JSON, Literate

const ROOT = normpath(joinpath(@__DIR__, ".."))

path = withenv("COLUMNS" => "120", "LINES" => "60") do
    Literate.notebook(joinpath(@__DIR__, "example.jl"), joinpath(ROOT, "notebooks"); execute=true, credit=false)
end
notebook = JSON.parsefile(path)
for cell in notebook["cells"], output in get(cell, "outputs", [])
    data = get(output, "data", Dict())
    haskey(data, "image/png") || continue
    delete!(data, "text/html")      # Makie's second copy of the plot
    occursin("Share of hours", join(cell["source"])) &&
        write(joinpath(ROOT, "docs", "assets", "winter.png"), base64decode(join(data["image/png"])))
end
write(path, JSON.json(notebook, 1))
