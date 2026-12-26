# Penguin body mass
A `targets` workflow in R: how fast body mass rises with flipper length, by species.

## Use it
`rig run make` builds what is out of date and writes:
- `output/slopes.parquet`: `species`, `n`, `grams_per_mm`
- `report.html`: the same as a table

If `rig` is missing, run `bash setup.sh` first. Do not edit files or install packages.

## Change it
- Run `bash setup.sh dev` once for devtools, testthat, lintr, `air` and `jarl`.
- Run R as `rig run script.R` or `rig run -e '...'`, so that it uses this project's packages.
- Add a package with `rig proj add <package>`, never `install.packages()`. Commit `rproj.toml` and `rproj.lock`.
- Before you finish: `air format .`, `jarl check .`, `rig run make`.
