# Choose the packages of the compatibility matrix: the most downloaded ones, plus groups that
# matter for workflows. Writes bench/packages/packages.csv and bench/install/sets/matrix.txt.
# Usage: Rscript bench/packages/select.R      (about 90 requests to cranlogs.r-pkg.org)
library(dplyr)
library(httr2)
library(purrr)

n_top <- 300
groups <- list(
  geospatial = "sf terra stars s2 units lwgeom raster sp exactextractr gdalraster gdalcubes vapour geos geoarrow wk
    tidyterra tmap leaflet leafem leafgl mapview mapgl mapsf rnaturalearth osmdata osrm tigris tidycensus spdep
    spatialreg gstat spatstat fasterize rmapshaper rstac sfnetworks ggspatial elevatr spatialsample landscapemetrics
    h3jsr rayshader lidR ncdf4 RNetCDF tidync CoordinateCleaner dismo classInt maps geosphere",
  web_apps = "shiny bslib shinyWidgets shinyjs shinydashboard plumber plumber2 httpuv golem shinytest2 DT reactable
    flexdashboard shinylive vetiver fiery websocket sass htmlwidgets crosstalk shinymanager",
  pipelines_parallel = "targets tarchetypes crew crew.cluster crew.aws.batch mirai mori mizu nanonext future furrr
    future.apply future.callr parallelly foreach doParallel doFuture clustermq batchtools callr processx promises
    later geotargets drake memoise",
  data_engines = "arrow nanoparquet duckdb duckplyr dbplyr DBI RSQLite RPostgres RMariaDB odbc data.table dtplyr collapse
    vroom readr fst qs2 hdf5r jsonlite RcppSimdJson yyjsonr adbcdrivermanager bigrquery sparklyr pins",
  modelling = "tidymodels parsnip recipes rsample tune workflows yardstick xgboost lightgbm ranger randomForest glmnet
    lme4 glmmTMB mgcv nlme survival torch keras3 tensorflow forecast fable tsibble prophet TMB emmeans marginaleffects
    broom broom.mixed fixest lavaan caret e1071 kernlab mice text2vec",
  bayesian = "rstan rstanarm brms posterior bayesplot loo tidybayes StanHeaders nimble rjags bridgesampling",
  documents = "knitr rmarkdown quarto gt gtsummary flextable officer kableExtra tinytable bookdown tinytex openxlsx2
    openxlsx writexl readxl pdftools",
  plots = "ggplot2 patchwork plotly ggrepel ragg svglite scales cowplot ggiraph highcharter gganimate magick rgl webshot2
    chromote ggdist ggridges lattice Cairo",
  developer_tools = "devtools usethis testthat roxygen2 lintr styler covr pkgdown rcmdcheck pkgload pkgbuild remotes pak renv
    spelling vdiffr mockery bench profvis reprex rextendr cpp11 Rcpp RcppArmadillo RcppEigen RcppParallel
    languageserver goodpractice urlchecker revdepcheck rhub",
  web_cloud_ai = "httr httr2 curl paws paws.storage aws.s3 googledrive googlesheets4 gargle gh rvest xml2 ellmer ragnar
    btw mcptools AzureStor Microsoft365R openssl sodium jose secretbase keyring vcr webmockr",
  text_graphs = "stringi stringr quanteda tidytext tokenizers hunspell tm igraph tidygraph ggraph visNetwork DiagrammeR",
  life_science = "ape vegan phytools Seurat rgbif EpiEstim EpiNow2 epitools incidence2 surveillance outbreaker2
    lubridate deSolve odin2 dust2",
  other_languages = "reticulate rJava JuliaCall V8 RcppTOML"
)
grouped <- imap(groups, \(x, group) tibble(package = strsplit(trimws(x), "\\s+")[[1]], group = group)) |> list_rbind()

cran <- available.packages(repos = "https://p3m.dev/cran/latest", type = "source")
unknown <- setdiff(grouped$package, rownames(cran))
if (length(unknown)) message("Not on CRAN, left out: ", paste(unknown, collapse = " "))

chunks <- split(rownames(cran), ceiling(seq_len(nrow(cran)) / 300))
downloads <- map(chunks, \(p) {
  request("https://cranlogs.r-pkg.org/downloads/total/last-month/") |>
    req_url_path_append(paste(p, collapse = ",")) |>
    req_retry(max_tries = 4)
}) |>
  req_perform_parallel(max_active = 6, progress = FALSE) |>
  map(\(r) map(resp_body_json(r), \(x) as_tibble(x[c("package", "downloads", "start", "end")])) |> list_rbind()) |>
  list_rbind() |>
  arrange(desc(downloads)) |>
  mutate(rank = row_number())
stopifnot(nrow(downloads) > 20000)

base <- rownames(installed.packages(priority = "base"))
chosen <- downloads |>
  left_join(summarise(grouped, groups = paste(group, collapse = " "), .by = package), join_by(package)) |>
  filter(rank <= n_top | !is.na(groups), !package %in% base) |>
  mutate(
    version = cran[package, "Version"], compiled = cran[package, "NeedsCompilation"] == "yes",
    groups = coalesce(groups, "")
  ) |>
  select(package, version, compiled, groups, downloads, rank, downloads_from = start, downloads_to = end)
write.csv(chosen, "bench/packages/packages.csv", row.names = FALSE)
writeLines(chosen$package, "bench/install/sets/matrix.txt")
cat(nrow(chosen), "packages:", sum(chosen$rank <= n_top), "of the top", n_top, "and", sum(chosen$groups != ""), "in groups;",
    sum(chosen$compiled), "need compiling from source\n")
print(count(tidyr::separate_longer_delim(filter(chosen, groups != ""), groups, " "), groups))
