# A SQL step on a big parquet file whose result is stored as parquet: through R, or written by duckdb itself.
# Run from bench/: Rscript run_capped.R remote/b6_c_copy.R
# Tasks (results/copy.csv). duckdb runs the query on up to 4 threads, except in the row that says 1; the R packages
# write on one thread (arrow: up to 4). Compared across methods: row count, a column sum and the number of labels.
source("_common.R")
suppressPackageStartupMessages({ library(DBI); library(duckdb) })
OUT <- "remote/results/copy.csv"; d0 <- bench_scratch("copy"); N <- 5e6; TH <- min(4L, bench_cores())
big <- file.path(d0, "big.parquet"); out <- file.path(d0, "out.parquet"); qs <- file.path(d0, "out.qs2")
con <- dbConnect(duckdb(shared_home = FALSE)); invisible(dbExecute(con, sprintf("SET threads = %d", TH)))
invisible(dbExecute(con, sprintf("COPY (SELECT i AS id, i %% 97 AS k, (i * 7919) %% 100003 / 100.0 AS x, (i * 104729) %% 1000003 / 1000.0 AS y,
  'name_' || (i %% 50000) AS label, i %% 2 = 0 AS flag FROM range(%d) t(i)) TO '%s' (FORMAT parquet)", as.integer(N), big)))
check <- function(p) {
  if (grepl("qs2$", p)) { d <- qs2::qs_read(p); return(c(nrow(d), sum(d$z), length(unique(d$label)))) }
  as.numeric(dbGetQuery(con, sprintf("SELECT count(*)::DOUBLE, fsum(z), count(DISTINCT label)::DOUBLE FROM '%s'", p)))
}
steps <- list(
  "filter and compute, half of 5,000,000 rows" = sprintf("SELECT id, k, x + y AS z, label FROM '%s' WHERE flag", big),
  "aggregate 5,000,000 rows to 50,000 groups" = sprintf("SELECT label, fsum(x + y) AS z, count(*) AS n FROM '%s' GROUP BY label ORDER BY label", big))
if (requireNamespace("arrow", quietly = TRUE)) arrow::set_cpu_count(TH)
threads <- \(k) invisible(dbExecute(con, sprintf("SET threads = %d", k)))
copy <- \(q) { dbExecute(con, sprintf("COPY (%s) TO '%s' (FORMAT parquet, COMPRESSION zstd)", q, out)); out }
for (task in names(steps)) {
  q <- steps[[task]]; message(task)
  time_methods("remote", task, N, list(
    "dbGetQuery(), then nanoparquet::write_parquet()" = \() { nanoparquet::write_parquet(dbGetQuery(con, q), out); out },
    "dbGetQuery(), then arrow::write_parquet()" = \() { arrow::write_parquet(dbGetQuery(con, q), out); out },
    "dbGetQuery(), then qs2::qs_save()" = \() { qs2::qs_save(dbGetQuery(con, q), qs); qs },
    "COPY (...) TO, duckdb writes the file" = \() copy(q),
    "COPY (...) TO, all on 1 thread" = \() { threads(1); on.exit(threads(TH)); copy(q) },
    "dbGetQuery(), then nanoparquet, all on 1 thread" = \() { threads(1); on.exit(threads(TH)); nanoparquet::write_parquet(dbGetQuery(con, q), out); out }),
    OUT, c("duckdb", "nanoparquet", "arrow", "qs2"), tolerance = 1e-3, value = check)
}
dbDisconnect(con, shutdown = TRUE); unlink(d0, recursive = TRUE)
