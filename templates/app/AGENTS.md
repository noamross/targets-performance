# Penguin slopes over HTTP
A plumber API (`api.R`) and a Shiny app (`app.R`) that call `R/functions.R`.

## Use it
`rig run api` or `rig run app` serves on port 8080, or on `PORT`.

If `rig` is missing, run `bash setup.sh` first.

## Change it
- Run `bash setup.sh dev` once for devtools, testthat, lintr, `air` and `jarl`.
- Run R as `rig run script.R` or `rig run -e '...'`, so that it uses this project's packages.
- Add a package with `rig proj add <package>`, never `install.packages()`. Commit `rproj.toml` and `rproj.lock`.
- A new file that the server reads needs a `COPY` in `Dockerfile` and a line in `.dockerignore`.
- Run slow work with `mirai::mirai()`, and pass it every function and value it uses.
- Before you finish: `air format .`, `jarl check .`, `bash test.sh` (needs Docker).
