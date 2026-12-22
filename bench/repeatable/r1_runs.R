# Does the same code give the same result on every run? Counts distinct results, not seconds.
# Run from bench/: Rscript run_capped.R repeatable/r1_runs.R
# results/runs.csv: `runs` repeats, `distinct` different results among them (1 = repeatable), `max_diff`
# the largest numeric difference between two runs.
source("_common.R")
OUT <- "repeatable/results/runs.csv"; RUNS <- 8L; TH <- min(4L, bench_cores())
add <- function(task, n, method, f, pkgs, runs = RUNS, notes = "") {
  v <- tryCatch(lapply(seq_len(runs), f), error = function(e) { message("  failed: ", conditionMessage(e)); NULL }); if (is.null(v)) return(invisible())
  h <- vapply(v, rlang::hash, ""); num <- all(vapply(v, is.numeric, NA)) && length(unique(lengths(v))) == 1
  gap <- if (num) max(vapply(v, \(x) max(abs(x - v[[1]])), 0)) else NA_real_
  message(sprintf("%s | %s: %d distinct in %d runs", task, method, length(unique(h)), runs))
  write_result(cbind(data.frame(topic = "repeatable", task = task, n = n, method = method, runs = runs, distinct = length(unique(h)),
    max_diff = gap, notes = notes, packages = pkg_versions(pkgs)), bench_env()), OUT)
}

if (requireNamespace("duckdb", quietly = TRUE)) {
  con <- DBI::dbConnect(duckdb::duckdb(shared_home = FALSE)); q <- \(sql) DBI::dbGetQuery(con, sql)
  invisible(DBI::dbExecute(con, sprintf("SET threads = %d", TH)))
  invisible(DBI::dbExecute(con, "CREATE TABLE t AS SELECT (hash(i) % 2000)::INT AS g, (hash(i * 3) % 100000)::INT AS k, (hash(i * 7) % 1000003) / 997.0 AS x FROM range(8000000) t(i)"))
  note <- sprintf("%d threads", TH)
  add("duckdb: row order of GROUP BY, 100,000 groups", 8e6, "no ORDER BY", \(i) q("SELECT k, count(*) AS n FROM t GROUP BY k")$k, "duckdb", notes = note)
  add("duckdb: row order of GROUP BY, 100,000 groups", 8e6, "ORDER BY k", \(i) q("SELECT k, count(*) AS n FROM t GROUP BY k ORDER BY k")$k, "duckdb", notes = note)
  agg <- \(e) \(i) q(sprintf("SELECT g, %s AS s FROM t GROUP BY g ORDER BY g", e))$s
  for (e in c("sum(x)", "avg(x)", "round(sum(x), 6)", "fsum(x)", "favg(x)", "sum(x::DECIMAL(18,6))", "stddev(x)", "count(*)"))
    add("duckdb: aggregates of decimal numbers, with ORDER BY", 8e6, e, agg(e), "duckdb", notes = note)
  invisible(DBI::dbExecute(con, "SET threads = 1"))
  for (e in c("sum(x)", "stddev(x)")) add("duckdb: aggregates of decimal numbers, with ORDER BY", 8e6, paste0(e, ", 1 thread"), agg(e), "duckdb", notes = "1 thread")
  DBI::dbDisconnect(con, shutdown = TRUE)
}

# Same data, thread count changes from run to run (as when a pipeline moves to another machine)
set.seed(1); n <- 4e6; d <- data.frame(g = sample(2000L, n, TRUE), x = runif(n) * 1000); ths <- rep(c(1L, 2L, TH), length.out = 6)
if (requireNamespace("data.table", quietly = TRUE)) {
  D <- data.table::as.data.table(d)
  add("grouped sum while the thread count changes", n, "data.table: D[, sum(x), keyby = g]", \(i) { data.table::setDTthreads(ths[i]); D[, .(s = sum(x)), keyby = g]$s }, "data.table", runs = 6L, notes = "threads 1, 2 and up to 4")
}
if (requireNamespace("collapse", quietly = TRUE)) {
  add("grouped sum while the thread count changes", n, "collapse::fsum(x, g)", \(i) unname(collapse::fsum(d$x, d$g, nthreads = ths[i])), "collapse", runs = 6L, notes = "threads 1, 2 and up to 4; one grouped vector always uses 1")
  add("sum of one column while the thread count changes", n, "collapse::fsum(x, nthreads = )", \(i) collapse::fsum(d$x, nthreads = ths[i]), "collapse", runs = 6L, notes = "threads 1, 2 and up to 4")
}
if (requireNamespace("arrow", quietly = TRUE)) { a <- arrow::arrow_table(x = d$x)
  add("sum of one column while the thread count changes", n, "arrow: sum(table$x)", \(i) { arrow::set_cpu_count(ths[i]); as.vector(sum(a$x)) }, "arrow", runs = 6L, notes = "threads 1, 2 and up to 4") }
add("sum of one column while the thread count changes", n, "base::sum(x)", \(i) sum(d$x), "base", runs = 6L)
add("grouped sum while the thread count changes", n, "base::rowsum()", \(i) as.vector(rowsum(d$x, d$g)), "base", runs = 6L)

# Random numbers in a parallel map: 2 workers, then 4
if (requireNamespace("mirai", quietly = TRUE)) {
  sim <- function(workers, seed, chunks) {
    mirai::daemons(workers, seed = seed, .compute = "rep"); on.exit(mirai::daemons(0, .compute = "rep"))
    parts <- split(1:8, cut(1:8, chunks, labels = FALSE))
    unlist(mirai::mirai_map(parts, \(p) vapply(p, \(k) stats::rnorm(1), 0), .compute = "rep")[], use.names = FALSE)
  }
  w <- c(2L, 4L, 2L, 4L)
  add("random numbers in a parallel map, 2 and 4 workers", 8, "no seed", \(i) sim(w[i], NULL, 4), "mirai", runs = 4L)
  add("random numbers in a parallel map, 2 and 4 workers", 8, "seed, one chunk per worker", \(i) sim(w[i], 1L, w[i]), "mirai", runs = 4L)
  add("random numbers in a parallel map, 2 and 4 workers", 8, "seed, always 4 chunks", \(i) sim(w[i], 1L, 4), "mirai", runs = 4L)
}
