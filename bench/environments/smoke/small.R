# Smoke test for the `small` set: attach, then use each package once.
source("/smoke/_check.R")
t0 <- proc.time()[["elapsed"]]
suppressPackageStartupMessages({
  library(dplyr); library(readr); library(httr2); library(jsonlite)
})
load_seconds <- proc.time()[["elapsed"]] - t0
url <- Sys.getenv("SMOKE_URL", "https://p3m.dev/__api__/status")
run_checks(list(
  dplyr = \() nrow(summarise(mtcars, m = mean(mpg), .by = cyl)) == 3,
  readr = \() {
    f <- tempfile(fileext = ".csv.gz")
    write_csv(mtcars, f)
    nrow(read_csv(f, show_col_types = FALSE)) == 32
  },
  https = \() resp_status(req_perform(request(url))) == 200,
  jsonlite = \() identical(fromJSON(toJSON(1:3)), 1:3)
), load_seconds)
