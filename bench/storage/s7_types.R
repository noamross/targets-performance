# Which column types survive writing and reading, by file format?
# Run from bench/: Rscript run_capped.R storage/s7_types.R
# results/types.csv: one row per type and format. `outcome`: "same" (identical()), "same values" (all.equal(), but
# stored differently, see detail), "changed" or "error"; `detail` says what changed.
source("storage/_storage.R")
OUT <- "storage/results/types.csv"; n <- 5L
types <- list(
  "whole numbers (integer)" = c(1:4, NA), "decimal numbers" = c(0.1, 1/3, NA, Inf, -2), "text" = c("a", "\u00e9", "", NA, "b c"), "true/false" = c(TRUE, FALSE, NA, TRUE, FALSE),
  "factor" = factor(c("lo", "hi", NA, "lo", "hi"), levels = c("lo", "hi", "never used")), "ordered factor" = factor(c("lo", "hi", NA, "lo", "hi"), levels = c("lo", "hi"), ordered = TRUE),
  "date" = as.Date("2024-01-01") + 0:4, "date-time, UTC" = as.POSIXct("2024-01-01 12:00:00.25", tz = "UTC") + 0:4,
  "date-time, other time zone" = as.POSIXct("2024-01-01 12:00", tz = "America/New_York") + 0:4, "duration (difftime)" = as.difftime(c(1.5, 2, NA, 4, 5), units = "mins"),
  "64-bit whole number (bit64)" = if (requireNamespace("bit64", quietly = TRUE)) bit64::as.integer64(c("9007199254740993", "2", NA, "4", "5")), "list of vectors" = list(1:2, 3L, integer(), 4:6, 7L),
  "column with a label attribute" = structure(c(1.5, 2, 3, 4, 5), label = "Weight (kg)"))
csv <- file.path(SCRATCH, "types.csv")
formats <- list(
  "saveRDS()" = list(\(x, p) saveRDS(x, p), readRDS), "qs2::qs_save()" = list(\(x, p) qs2::qs_save(x, p), qs2::qs_read),
  "nanoparquet" = list(\(x, p) nanoparquet::write_parquet(x, p), nanoparquet::read_parquet), "arrow (parquet)" = list(\(x, p) arrow::write_parquet(x, p), arrow::read_parquet),
  "duckdb (parquet)" = list(\(x, p) duck_write(x, p), duck_read),
  "CSV, data.table" = list(\(x, p) data.table::fwrite(x, p), \(p) data.table::fread(p, na.strings = "")), "CSV, readr" = list(\(x, p) readr::write_csv(x, p, na = ""), \(p) readr::read_csv(p, show_col_types = FALSE)))
packages <- c("qs2::qs_save()" = "qs2", nanoparquet = "nanoparquet", "arrow (parquet)" = "arrow", "duckdb (parquet)" = "duckdb", "CSV, data.table" = "data.table", "CSV, readr" = "readr")
compare <- function(a, b) {
  if (identical(a, b)) return(c("same", ""))
  ca <- class(a)[1]; cb <- class(b)[1]
  if (ca != cb) return(c("changed", sprintf("becomes %s", cb)))
  near <- \(u, v) isTRUE(all.equal(unclass(u), unclass(v), check.attributes = FALSE, tolerance = 1e-12))
  if (inherits(a, "POSIXct")) {
    if (!near(a, b) && near(trunc(as.numeric(a)), b)) return(c("changed", "fractions of a second lost"))
    za <- attr(a, "tzone"); zb <- attr(b, "tzone"); if (is.null(zb)) zb <- ""
    if (near(a, b) && !identical(za, zb)) return(c("changed", sprintf("same instant, time zone %s", if (nzchar(zb)) paste("becomes", zb) else "lost")))
  }
  if (inherits(a, "difftime") && near(as.numeric(a, units = "secs"), as.numeric(b, units = "secs")) && units(a) != units(b)) return(c("same values", sprintf("unit becomes %s", units(b))))
  if (is.character(a) && identical(replace(a, a %in% "", NA), b)) return(c("changed", "empty text becomes missing"))
  if (!near(a, b)) return(c("changed", "values differ"))
  if (is.factor(a) && !identical(levels(a), levels(b))) return(c("changed", "unused level lost"))
  lost <- setdiff(names(attributes(a)), names(attributes(b))); if (length(lost)) return(c("changed", paste("attribute lost:", paste(lost, collapse = ", "))))
  c("same values", if (typeof(a) != typeof(b)) sprintf("stored as %s, not %s", typeof(b), typeof(a)) else if (is.double(a)) "the last digits can differ" else "attributes differ")
}
for (t in names(types)) for (f in names(formats)) {
  if (is.null(types[[t]]) || (f %in% names(packages) && !requireNamespace(packages[[f]], quietly = TRUE))) next
  x <- data.frame(id = 1:n); x$v <- types[[t]]; p <- file.path(SCRATCH, "types.bin"); unlink(p)
  r <- tryCatch({ suppressWarnings(formats[[f]][[1]](x, p)); y <- as.data.frame(suppressWarnings(formats[[f]][[2]](p))); compare(x$v, y$v) },
    error = \(e) c("error", substr(gsub("[\r\n,]+", " ", conditionMessage(e)), 1, 100)))
  message(sprintf("%-32s %-18s %-12s %s", t, f, r[1], r[2]))
  write_result(cbind(data.frame(topic = "storage", task = t, n = n, method = f, outcome = r[1], detail = r[2],
    packages = if (f %in% names(packages)) pkg_versions(packages[[f]]) else "base"), bench_env()), OUT)
}
