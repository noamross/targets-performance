# What works in this environment? Runs under native R and, through webr.mjs, under webR.
#
# Rscript capabilities.R            list probe names
# Rscript capabilities.R a b ...    run those probes; one line each:
#   CAP|name|ok or fail|seconds|detail
# Uses only base R itself, so a missing package is a result, not a crash.

probes <- list()

in_dir <- function(code) {
  dir <- tempfile("cap")
  dir.create(dir)
  old <- setwd(dir)
  on.exit(setwd(old))
  force(code)
}
probes$https <- \() {
  url <- Sys.getenv("SMOKE_URL", "https://p3m.dev/__api__/status")
  httr2::resp_status(httr2::req_perform(httr2::req_timeout(httr2::request(url), 20))) == 200
}
probes$compiler <- \() in_dir({
  writeLines("int one(void) { return 1; }", "one.c")
  system2(file.path(R.home("bin"), "R"), c("CMD", "SHLIB", "one.c"), stdout = FALSE, stderr = FALSE) == 0
})

# Data ----
probes$arrow <- \() {
  f <- tempfile(fileext = ".parquet")
  arrow::write_parquet(mtcars, f, compression = "zstd")
  nrow(arrow::read_parquet(f)) == 32
}
probes$arrow_s3 <- \() arrow::arrow_with_s3()
probes$nanoparquet <- \() {
  f <- tempfile(fileext = ".parquet")
  nanoparquet::write_parquet(mtcars, f)
  nrow(nanoparquet::read_parquet(f)) == 32
}
duck <- function(sql) {
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  for (statement in head(sql, -1)) DBI::dbExecute(con, statement)
  DBI::dbGetQuery(con, tail(sql, 1))[[1]]
}
probes$duckdb <- \() duck("select sum(range) from range(1000)") == 499500
probes$duckdb_parquet <- \() {
  f <- tempfile(fileext = ".parquet")
  duck(c(sprintf("copy (select range x from range(10)) to '%s' (format parquet)", f),
         sprintf("select count(*) from read_parquet('%s')", f))) == 10
}
probes$duckdb_httpfs <- \() duck(c("install httpfs", "load httpfs", "select 1")) == 1
probes$qs2 <- \() {
  f <- tempfile()
  qs2::qs_save(mtcars, f)
  identical(qs2::qs_read(f), mtcars)
}
probes$sf <- \() {
  nc <- sf::st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE)
  xy <- sf::st_coordinates(sf::st_transform(sf::st_sfc(sf::st_point(c(-77, 38.9)), crs = 4326), 5070))
  nrow(nc) == 100 && abs(xy[1] - 1620000) < 50000
}
probes$openxlsx2 <- \() {
  f <- tempfile(fileext = ".xlsx")
  openxlsx2::write_xlsx(mtcars, f)
  nrow(openxlsx2::read_xlsx(f)) == 32
}
probes$openxlsx2_zip <- \() {
  options(openxlsx2.no_utils_zip = TRUE) # write with the package zip, not with a zip program
  loadNamespace("zip")
  probes$openxlsx2()
}

# Geospatial ----
nc_counties <- function() sf::st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE)
elevation <- function() terra::rast(system.file("ex/elev.tif", package = "terra"))
probes$sf_geopackage <- \() {
  f <- tempfile(fileext = ".gpkg")
  sf::st_write(sf::st_transform(nc_counties(), 5070), f, quiet = TRUE)
  nrow(sf::st_read(f, quiet = TRUE)) == 100
}
probes$s2_lwgeom <- \() {
  km <- as.numeric(sf::st_distance(
    sf::st_sfc(sf::st_point(c(-77, 38.9)), crs = 4326), sf::st_sfc(sf::st_point(c(2.35, 48.85)), crs = 4326)
  )) / 1000
  perimeter <- as.numeric(lwgeom::st_perimeter(sf::st_transform(nc_counties()[1, ], 5070)))
  abs(km - 6160) < 60 && perimeter > 1e5
}
probes$terra_raster <- \() {
  f <- tempfile(fileext = ".tif")
  r <- terra::project(elevation(), "EPSG:3035")
  terra::writeRaster(r, f)
  lux <- terra::vect(system.file("ex/lux.shp", package = "terra"))
  means <- terra::extract(terra::rast(f), terra::project(lux, "EPSG:3035"), mean, na.rm = TRUE)
  nrow(means) == 12 && all(means[[2]] > 100)
}
probes$terra_remote_tif <- \() {
  url <- "/vsicurl/https://raw.githubusercontent.com/rspatial/terra/master/inst/ex/elev.tif"
  terra::ncell(terra::rast(url)) == 8550
}
probes$stars <- \() {
  x <- stars::read_stars(system.file("tif/L7_ETMs.tif", package = "stars"))
  y <- stars::st_warp(x, crs = 4326)
  length(dim(y)) == 3 && sf::st_crs(y)$epsg == 4326
}
probes$exactextractr <- \() {
  lux <- sf::st_read(system.file("ex/lux.shp", package = "terra"), quiet = TRUE)
  length(exactextractr::exact_extract(elevation(), lux, "mean", progress = FALSE)) == 12
}
probes$spatial_models <- \() {
  nc <- sf::st_transform(nc_counties(), 5070)
  moran <- spdep::moran.test(nc$SID74 / nc$BIR74, spdep::nb2listw(spdep::poly2nb(nc), zero.policy = TRUE), zero.policy = TRUE)
  fit <- gstat::variogram(SID74 ~ 1, nc)
  moran$p.value < 1 && nrow(fit) > 3
}
probes$tmap_png <- \() {
  f <- tempfile(fileext = ".png")
  tmap::tmap_save(tmap::tm_shape(nc_counties()) + tmap::tm_polygons("AREA"), f, width = 4, height = 3, dpi = 72)
  file.size(f) > 3000
}
probes$leaflet_html <- \() {
  f <- tempfile(fileext = ".html")
  map <- leaflet::addPolygons(leaflet::leaflet(sf::st_transform(nc_counties(), 4326)))
  htmlwidgets::saveWidget(map, f, selfcontained = FALSE)
  file.size(f) > 1e4
}
probes$duckdb_spatial <- \() {
  duck(c("install spatial", "load spatial", "select st_area(st_geomfromtext('POLYGON((0 0,2 0,2 2,0 2,0 0))'))")) == 4
}
# Not pass or fail: how many formats this GDAL reads, and its version.
probes$gdal_drivers <- \() {
  drivers <- union(sf::st_drivers("vector")$name, sf::st_drivers("raster")$name)
  wanted <- c("GPKG", "GeoJSON", "FlatGeobuf", "Parquet", "OpenFileGDB", "netCDF", "HDF5", "COG", "Zarr", "PMTiles")
  versions <- sf::sf_extSoftVersion()
  stop("GDAL ", versions[["GDAL"]], ", PROJ ", versions[["proj.4"]], ", GEOS ", versions[["GEOS"]], ", ",
       length(drivers), " drivers. Missing: ", paste(setdiff(wanted, drivers), collapse = " "))
}

# Parallel ----
probes$mirai <- \() {
  mirai::daemons(2)
  on.exit(mirai::daemons(0))
  pid <- mirai::mirai(Sys.getpid(), .timeout = 20000)[]
  is.integer(pid) && pid != Sys.getpid()
}
probes$mori <- \() {
  x <- mori::share(as.numeric(1:1e6))
  mirai::daemons(1)
  on.exit(mirai::daemons(0))
  total <- mirai::mirai(sum(x), x = x, .timeout = 20000)[]
  mori::is_shared(x) && total == sum(as.numeric(1:1e6))
}
probes$mizu <- \() {
  pool <- mizu::mizu_pool(2L)
  on.exit(mizu::mizu_pool_stop(pool))
  mizu::mizu_collect(mizu::mizu_submit(pool, 1 + 1)) == 2
}
probes$crew <- \() {
  controller <- crew::crew_controller_local(workers = 1)
  controller$start()
  on.exit(controller$terminate())
  controller$push(name = "a", command = 1 + 1)
  controller$wait(seconds_timeout = 30)
  controller$pop()$result[[1]] == 2
}

# targets ----
pipeline <- function(header, ...) in_dir({
  writeLines(c("library(targets)", header,
    "list(tar_target(x, 1:4), tar_target(y, x^2, pattern = map(x)), tar_target(z, sum(y)))"
  ), "_targets.R")
  targets::tar_make(reporter = "silent", ...)
  targets::tar_read(z) == 30
})
probes$targets_default <- \() pipeline("")
probes$targets_in_process <- \() pipeline("", callr_function = NULL)
probes$targets_crew <- \() {
  pipeline("tar_option_set(controller = crew::crew_controller_local(workers = 2))")
}

# Documents ----
document <- function(format) {
  loadNamespace("ggplot2") # knitr would write the error into the page and carry on
  c("---", "title: Test", paste("format:", format), "---", "", "```{r}",
    "ggplot2::ggplot(mtcars, ggplot2::aes(wt, mpg)) + ggplot2::geom_point()", "```")
}
probes$plot_png <- \() {
  f <- tempfile(fileext = ".png")
  p <- ggplot2::ggplot(mtcars, ggplot2::aes(wt, mpg)) + ggplot2::geom_point()
  ggplot2::ggsave(f, p, width = 4, height = 3, dpi = 72)
  file.size(f) > 3000
}
probes$knitr <- \() in_dir({
  writeLines(document("html"), "a.qmd")
  knitr::knit("a.qmd", "a.md", quiet = TRUE)
  any(grepl("figure/", readLines("a.md")))
})
probes$pandoc_rmarkdown <- \() in_dir({
  writeLines(sub("format: html", "output: html_document", document("html")), "a.Rmd")
  rmarkdown::render("a.Rmd", quiet = TRUE)
  file.size("a.html") > 1e4
})
render_with <- function(cli, format, out) in_dir({
  if (!nzchar(Sys.which(cli))) stop(cli, " is not on PATH")
  writeLines(document(format), "a.qmd")
  Sys.setenv(QUARTO_R = file.path(R.home("bin"), "Rscript")) # Quarto 2 finds R only here or on the PATH
  log <- suppressWarnings(system2(cli, c("render", "a.qmd"), stdout = TRUE, stderr = TRUE))
  if (!file.exists(out)) stop(tail(log[nzchar(log)], 1))
  file.size(out) > 1500
})
probes$quarto_html <- \() render_with("quarto", "html", "a.html")
probes$quarto_pdf_typst <- \() render_with("quarto", "typst", "a.pdf")
probes$quarto2_html <- \() render_with("q2", "html", "a.html")

# Web apps: start one in another process, then ask for four 1-second tasks at once ----
with_app <- function(name, code) {
  loadNamespace(name)
  apps <- file.path(Sys.getenv("here", "."), "../../containers/apps")
  port <- httpuv::randomPort()
  app <- processx::process$new(file.path(R.home("bin"), "Rscript"), c(file.path(apps, "serve.R"), name, port))
  on.exit(app$kill_tree())
  url <- paste0("http://127.0.0.1:", port)
  for (i in 1:120) {
    up <- tryCatch(curl::curl_fetch_memory(url)$status_code < 500, error = \(e) FALSE)
    if (up) break
    Sys.sleep(0.25)
  }
  if (!up) stop("no answer after 30 s")
  code(url)
}
four_at_once <- function(url) {
  # With multiplexing, curl holds back the other requests until the first one has its answer.
  pool <- curl::new_pool(multiplex = FALSE)
  round <- function() {
    ok <<- 0
    for (i in 1:4) curl::curl_fetch_multi(url, done = \(r) ok <<- ok + (r$status_code == 200), pool = pool)
    curl::multi_run(timeout = 60, pool = pool)
  }
  ok <- 0
  round() # each worker loads its packages at its first task
  start <- Sys.time()
  round()
  seconds <- as.numeric(Sys.time() - start, units = "secs")
  if (ok < 4) stop(ok, " of 4 answered")
  if (seconds > 3) stop("4 tasks of 1 s took ", round(seconds, 1), " s")
  TRUE
}
probes$plumber_async <- \() with_app("plumber", \(url) four_at_once(paste0(url, "/async")))
probes$plumber2_async <- \() with_app("plumber2", \(url) four_at_once(paste0(url, "/async")))
probes$shiny_page <- \() with_app("shiny", \(url) curl::curl_fetch_memory(url)$status_code == 200)
probes$shiny_async <- \() {
  mirai::daemons(1)
  on.exit(mirai::daemons(0))
  server <- function(input, output, session) {
    task <- shiny::ExtendedTask$new(\(x) mirai::mirai(x * 2, x = x))
    shiny::observeEvent(input$go, task$invoke(21))
    output$answer <- shiny::renderText(task$result())
  }
  shiny::testServer(server, {
    session$setInputs(go = 1)
    for (i in 1:100) {
      later::run_now(0.1)
      session$flushReact()
      answer <- tryCatch(output$answer, error = \(e) "")
      if (identical(answer, "42")) break
    }
    if (!identical(answer, "42")) stop("the task did not finish")
  })
  TRUE
}

# Developer tools, on a one-function package ----
tiny_package <- function(code, compiled = FALSE) in_dir({
  for (d in c("R", "tests/testthat", if (compiled) "src")) dir.create(file.path("tiny", d), recursive = TRUE)
  writeLines(c(
    "Package: tiny", "Title: Double a Number", "Version: 0.0.1",
    "Authors@R: person('A', 'B', email = 'a@example.org', role = c('aut', 'cre'))",
    "Description: Doubles a number, to try developer tools.", "License: CC0", "Encoding: UTF-8",
    "Suggests: testthat", "Config/testthat/edition: 3"
  ), "tiny/DESCRIPTION")
  body <- if (compiled) ".Call(C_twice, as.numeric(x))" else "x * 2"
  writeLines(c(
    "#' Double a number", "#' @param x A number.", "#' @return Twice `x`.", "#' @export",
    if (compiled) "#' @useDynLib tiny, C_twice = twice", paste0("twice <- function(x) ", body)
  ), "tiny/R/twice.R")
  writeLines(c("library(testthat)", "library(tiny)", "test_check('tiny')"), "tiny/tests/testthat.R")
  writeLines("test_that('it doubles', expect_equal(twice(2), 4))", "tiny/tests/testthat/test-twice.R")
  if (compiled) writeLines(c(
    "#include <Rinternals.h>",
    "SEXP twice(SEXP x) { return ScalarReal(2 * asReal(x)); }"
  ), "tiny/src/twice.c")
  if (compiled) writeLines(c("export(twice)", "useDynLib(tiny, C_twice = twice)"), "tiny/NAMESPACE")
  force(code)
})
probes$testthat <- \() tiny_package({
  results <- as.data.frame(testthat::test_local("tiny", reporter = "silent", load_package = "source"))
  nrow(results) == 1 && results$failed == 0 && !results$error
})
probes$roxygen2 <- \() tiny_package({
  roxygen2::roxygenise("tiny")
  file.exists("tiny/man/twice.Rd")
})
probes$devtools_load_all <- \() tiny_package({
  devtools::load_all("tiny", quiet = TRUE)
  get("twice", asNamespace("tiny"))(2) == 4
}, compiled = TRUE)
probes$r_cmd_check <- \() tiny_package({
  roxygen2::roxygenise("tiny")
  check <- rcmdcheck::rcmdcheck("tiny", args = "--no-manual", quiet = TRUE, error_on = "never")
  if (length(check$errors)) stop(check$errors[[1]])
  TRUE
})
probes$covr <- \() tiny_package({
  roxygen2::roxygenise("tiny")
  covr::percent_coverage(covr::package_coverage("tiny", quiet = TRUE)) == 100
})
probes$pkgdown <- \() tiny_package({
  roxygen2::roxygenise("tiny")
  pkgdown::build_reference(pkgdown::as_pkgdown("tiny", override = list(destination = "site")), preview = FALSE, lazy = FALSE)
  length(list.files("tiny/site", "twice.html", recursive = TRUE)) == 1
})
probes$lintr <- \() length(lintr::lint(text = "x = 1", linters = lintr::assignment_linter())) == 1
probes$styler <- \() identical(as.character(styler::style_text("x=1")), "x <- 1")
cli_tool <- function(tool, args, text, file, check) in_dir({
  if (!nzchar(Sys.which(tool))) stop(tool, " is not on PATH")
  writeLines(text, file)
  out <- suppressWarnings(system2(tool, c(args, file), stdout = TRUE, stderr = TRUE))
  check(out, readLines(file)) || stop(paste(tail(out[nzchar(out)], 2), collapse = " "))
})
probes$air <- \() cli_tool("air", "format", "x<-c(1,2)", "a.R", \(out, file) file == "x <- c(1, 2)")
probes$jarl <- \() cli_tool("jarl", "check", "any(is.na(x))", "a.R", \(out, file) any(grepl("any_is_na|anyNA", out)))
probes$panache <- \() cli_tool("panache", "format", c("Title", "=====", "", "*  a"), "a.qmd", \(out, file) any(file == "# Title"))
probes$polars <- \() {
  if (!requireNamespace("polars", quietly = TRUE)) {
    lib <- tempfile("lib")
    dir.create(lib)
    .libPaths(c(lib, .libPaths()))
    Sys.setenv(NOT_CRAN = "true")
    repos <- c("https://community.r-multiverse.org", "https://cloud.r-project.org")
    utils::install.packages("polars", lib, repos, quiet = TRUE)
  }
  df <- polars::pl$DataFrame(a = 1:3)
  as.data.frame(df$select(polars::pl$col("a")$sum()))[[1]] == 6
}

run_probe <- function(name) {
  start <- proc.time()[["elapsed"]]
  detail <- ""
  passed <- tryCatch(
    suppressMessages(suppressWarnings(isTRUE(as.logical(probes[[name]]())))),
    error = \(e) {
      detail <<- gsub("[|\r\n]+", " ", conditionMessage(e))
      FALSE
    }
  )
  seconds <- proc.time()[["elapsed"]] - start
  outcome <- if (passed) "ok" else if (name == "gdal_drivers" && startsWith(detail, "GDAL")) "info" else "fail"
  sprintf("CAP|%s|%s|%.1f|%s", name, outcome, seconds, substr(detail, 1, 200))
}

requested <- commandArgs(trailingOnly = TRUE)
if (length(requested)) {
  for (name in requested) cat(run_probe(name), "\n", sep = "")
} else {
  cat(names(probes), sep = "\n")
}
