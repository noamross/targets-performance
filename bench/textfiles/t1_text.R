# Reading and writing text files, and turning text into dates.
# Run from bench/: Rscript run_capped.R textfiles/t1_text.R
# Tasks (results/text.csv), on a CSV of 500,000 rows and 6 columns; `notes` holds the file sizes. Compared across methods:
# number of rows, column sums, text length and number of distinct groups.
source("_common.R")
OUT <- "textfiles/results/text.csv"
PKGS <- c("data.table", "readr", "duckdb", "arrow", "nanoparquet", "lubridate")
d0 <- bench_scratch("textfiles"); f <- file.path(d0, "in.csv"); o <- file.path(d0, "out.csv"); pq <- file.path(d0, "in.parquet")
options(readr.show_col_types = FALSE, readr.show_progress = FALSE, arrow.use_altrep = FALSE) # arrow: build real columns, not lazy ones
TH <- min(4L, bench_cores())
if (requireNamespace("arrow", quietly = TRUE)) arrow::set_cpu_count(TH)
set.seed(1); n <- 5e5
d <- data.frame(id = seq_len(n), date = as.character(as.Date("2020-01-01") + sample(1500, n, TRUE)), g = sample(letters, n, TRUE),
  x = round(runif(n), 6), y = round(rnorm(n), 6), z = sprintf("text %d", sample(n)))
data.table::fwrite(d, f); nanoparquet::write_parquet(d, pq)
duck <- function(sql) { con <- DBI::dbConnect(duckdb::duckdb(shared_home = FALSE)); on.exit(DBI::dbDisconnect(con, shutdown = TRUE)); DBI::dbExecute(con, sprintf("SET threads = %d", TH)); DBI::dbGetQuery(con, sql) }
check <- function(v) c(nrow(v), sum(v$x), if ("y" %in% names(v)) c(sum(v$y), sum(nchar(v$z)), sum(v$id)), length(unique(v$g)))
SIZES <- sprintf("CSV file %.1f MB; parquet copy %.1f MB", file.size(f) / 1e6, file.size(pq) / 1e6)
run <- function(task, methods, value) { message(task); time_methods("textfiles", task, n, methods, OUT, PKGS, tolerance = 1e-6, value = value, notes = SIZES) }

run("read the whole CSV", setNames(list(
  \() read.csv(f), \() readr::read_csv(f, lazy = FALSE, num_threads = TH), \() data.table::fread(f, nThread = 1), \() data.table::fread(f, nThread = TH),
  \() arrow::read_csv_arrow(f), \() duck(sprintf("SELECT * FROM read_csv('%s')", f)), \() nanoparquet::read_parquet(pq)),
  c("read.csv()", "readr::read_csv(), up to 4 threads", "data.table::fread(), 1 thread", "data.table::fread(), up to 4 threads",
    "arrow::read_csv_arrow(), up to 4 threads", "duckdb: read_csv() in SQL, up to 4 threads", "nanoparquet::read_parquet() of a parquet copy")), check)
run("read 2 of the 6 columns", setNames(list(
  \() read.csv(f, colClasses = c("NULL", "NULL", NA, NA, "NULL", "NULL")), \() readr::read_csv(f, col_select = c(g, x), lazy = FALSE, num_threads = TH),
  \() data.table::fread(f, select = c("g", "x"), nThread = TH), \() duck(sprintf("SELECT g, x FROM read_csv('%s')", f)),
  \() nanoparquet::read_parquet(pq, col_select = c("g", "x"))),
  c("read.csv(colClasses = \"NULL\")", "readr::read_csv(col_select = ), up to 4 threads", "data.table::fread(select = ), up to 4 threads", "duckdb: read_csv() in SQL, up to 4 threads", "nanoparquet::read_parquet() of a parquet copy")), check)
run("write the CSV", setNames(list(
  \() { write.csv(d, o, row.names = FALSE); o }, \() { readr::write_csv(d, o, num_threads = TH); o }, \() { data.table::fwrite(d, o, nThread = 1); o }, \() { data.table::fwrite(d, o, nThread = TH); o }),
  c("write.csv()", "readr::write_csv(), up to 4 threads", "data.table::fwrite(), 1 thread", "data.table::fwrite(), up to 4 threads")), \(p) check(data.table::fread(p)))
run("turn 500,000 date strings (1,500 distinct) into dates", list(
  "as.Date(x)" = \() as.Date(d$date), "as.Date(x, format = \"%Y-%m-%d\")" = \() as.Date(d$date, format = "%Y-%m-%d"),
  "as.Date(unique(x))[match(x, unique(x))]" = \() { u <- unique(d$date); as.Date(u)[match(d$date, u)] },
  "lubridate::ymd(x)" = \() lubridate::ymd(d$date), "readr::parse_date(x)" = \() readr::parse_date(d$date)), as.numeric)
unlink(d0, recursive = TRUE)
