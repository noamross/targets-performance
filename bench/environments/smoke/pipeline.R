# Smoke test for the `pipeline` set. Targets what tends to break in portable
# binaries: bundled GDAL/PROJ data, fonts, codecs, extensions, workers.
source("/smoke/_check.R")
t0 <- proc.time()[["elapsed"]]
suppressPackageStartupMessages({
  library(tidyverse); library(targets); library(tarchetypes); library(crew)
  library(httr2); library(jsonlite); library(duckdb); library(arrow)
  library(qs2); library(sf); library(openxlsx2); library(gt)
})
load_seconds <- proc.time()[["elapsed"]] - t0
url <- Sys.getenv("SMOKE_URL", "https://p3m.dev/__api__/status")
run_checks(list(
  https = \() resp_status(req_perform(request(url))) == 200,
  parquet_zstd = \() {
    f <- tempfile(fileext = ".parquet")
    write_parquet(mtcars, f, compression = "zstd")
    nrow(read_parquet(f)) == 32
  },
  arrow_s3 = \() arrow_with_s3(),
  duckdb = \() {
    con <- dbConnect(duckdb())
    on.exit(dbDisconnect(con, shutdown = TRUE))
    dbGetQuery(con, "select sum(range) s from range(1000)")$s == 499500
  },
  duckdb_httpfs = \() {
    con <- dbConnect(duckdb())
    on.exit(dbDisconnect(con, shutdown = TRUE))
    dbExecute(con, "install httpfs")
    dbExecute(con, "load httpfs") == 0
  },
  qs2 = \() {
    f <- tempfile()
    qs_save(mtcars, f)
    identical(qs_read(f), mtcars)
  },
  gdal_read = \() nrow(st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE)) == 100,
  proj_transform = \() {
    p <- st_transform(st_sfc(st_point(c(-77, 38.9)), crs = 4326), 5070)
    abs(st_coordinates(p)[1] - 1620000) < 50000
  },
  ggplot_png = \() {
    f <- tempfile(fileext = ".png")
    ggsave(f, ggplot(mtcars, aes(wt, mpg)) + geom_point() + labs(title = "Fonts"),
           width = 4, height = 3, dpi = 72)
    file.size(f) > 3000
  },
  openxlsx2 = \() {
    f <- tempfile(fileext = ".xlsx")
    write_xlsx(mtcars, f)
    nrow(read_xlsx(f)) == 32
  },
  gt = \() nchar(as_raw_html(gt(head(mtcars)))) > 1000,
  datatable = \() data.table::as.data.table(mtcars)[, .N, by = cyl][, sum(N)] == 32,
  targets_crew = \() {
    old <- setwd(tempfile_dir <- {d <- tempfile(); dir.create(d); d})
    on.exit(setwd(old))
    writeLines(c(
      "library(targets)",
      "tar_option_set(controller = crew::crew_controller_local(workers = 2))",
      "list(tar_target(x, 1:4), tar_target(y, x^2, pattern = map(x)), tar_target(z, sum(y)))"
    ), "_targets.R")
    tar_make(reporter = "silent")
    tar_read(z) == 30
  }
), load_seconds)
