# One big table, 8 readers that each need 2 of its 12 columns and 1 of its 8 keys. How should it be stored?
# Run from bench/: Rscript run_capped.R targets_mech/c11_partial_readers.R
# Tasks (results/c11_partial_readers.csv, wall_s of one tar_make()): build everything, rebuild after editing every
# reader, after editing one reader, and after new data for one key. `completed` = targets that ran. All layouts
# must give the same values. The table has two text columns: 1.2 million rows, about 150 MB in memory.
source("targets_mech/_tm.R")
OUT <- "targets_mech/results/c11_partial_readers.csv"
FMT <- normalizePath("../skills/targets-performance/scripts/formats.R")
K <- 8L; N <- 1.2e6; UNIX <- .Platform$OS.type == "unix"
has <- function(p) requireNamespace(p, quietly = TRUE)
helpers <- sprintf('
Sys.setenv(OMP_NUM_THREADS = "1", R_DATATABLE_NUM_THREADS = "1")
KEYS <- 1:%d
make_tbl <- function(bump = 0) {
  n <- %d; set.seed(1); d <- data.frame(key = sort(rep_len(KEYS, n)))
  for (j in 1:9) d[[paste0("x", j)]] <- runif(n)
  d$label <- sample(sprintf("label %%05d", 1:5000), n, TRUE); d$note <- sprintf("note %%d %%s", seq_len(n), d$label)
  if (bump > 0) d$x1[d$key == 1L] <- d$x1[d$key == 1L] + bump
  d
}
use <- function(d) { spin(0.2); sum(d$x1 * d$x2) }
pick <- function(d, k) d[d$key == k, c("x1", "x2")]
write_pq <- function(d, f) { dir.create(dirname(f), FALSE, TRUE); nanoparquet::write_parquet(d, f); f }
write_parts <- function(d) vapply(KEYS, function(k) write_pq(d[d$key == k, ], sprintf("data/part-%%02d.parquet", k)), "")
read_np <- function(f, k) pick(nanoparquet::read_parquet(f, col_select = c("key", "x1", "x2")), k)
read_duck <- function(f, k) { con <- DBI::dbConnect(duckdb::duckdb(shared_home = FALSE)); on.exit(DBI::dbDisconnect(con, shutdown = TRUE)); DBI::dbExecute(con, "SET threads = 1"); DBI::dbGetQuery(con, sprintf("SELECT x1, x2 FROM read_parquet(\'%%s\') WHERE key = %%d", f, k)) }
', K, as.integer(N))
each <- function(expr, opts = "") sprintf('lapply(KEYS, function(i) tar_target_raw(paste0("c", i), substitute(%s, list(K = i))%s))', expr, opts)
big_file <- 'tar_target(big, write_pq(make_tbl(bump = 0), "data/big.parquet"), format = "file")'
layouts <- list(
  "whole object, qs format" = sprintf('c(list(tar_target(big, make_tbl(bump = 0), format = "qs")), %s)', each("use(pick(big, K))")),
  "one parquet file, readers use nanoparquet" = sprintf("c(list(%s), %s)", big_file, each("use(read_np(big, K))")),
  "one parquet file, readers use duckdb" = sprintf("c(list(%s), %s)", big_file, each("use(read_duck(big, K))")),
  "shared memory (mori)" = if (UNIX && has("mori")) sprintf('c(list(tar_target(big, mori::share(make_tbl(bump = 0)), format = format_qs_shared, memory = "persistent", deployment = "main", storage = "main", retrieval = "main")), %s)', each("use(pick(big, K))", ', retrieval = "main"')),
  "tar_group branches" = 'list(tar_target(big, dplyr::mutate(make_tbl(bump = 0), tar_group = key), iteration = "group", format = "qs"), tar_target(c, use(big), pattern = map(big)))',
  "one parquet file per key" = 'list(tar_target(paths, write_parts(make_tbl(bump = 0))), tar_target(part, paths, pattern = map(paths), format = "file"), tar_target(c, use(nanoparquet::read_parquet(part, col_select = c("x1", "x2"))), pattern = map(part)))',
  "one target, inner pool (mizu)" = if (has("mizu")) sprintf('list(tar_target(big, make_tbl(bump = 0), format = "qs", deployment = "main"), tar_target(c, { p <- mizu::mizu_pool(n_workers = %d); on.exit(mizu::mizu_pool_stop(p)); mizu::mizu_collect(mizu::mizu_map(p, KEYS, function(k, big, spin) { d <- big[big$key == k, c("x1", "x2")]; spin(0.2); sum(d$x1 * d$x2) }, big = big, spin = spin, .template = numeric(1))) }, deployment = "main"))', NP3))
steps <- c("build everything", "after editing every reader", "after editing one reader", "after new data for one key")
collect <- 'm <- tar_meta(fields = c("name", "type")); cn <- sort(m$name[grepl("^c([0-9]|$|_)", m$name) & m$type != "pattern"])
  s <- m$name[grepl("^c[0-9]+$", m$name) & m$type == "stem"]
  res$val[[k]] <- unname(unlist(if (length(s)) vapply(s[order(as.integer(sub("c", "", s)))], function(x) tar_read_raw(x), 0) else tar_read(c)))'
between <- paste0(collect, '
  if (k == 1) tar_invalidate(tidyselect::matches("^c([0-9]|$|_)")); if (k == 2) tar_invalidate(tidyselect::all_of(cn[1]))
  if (k == 3) { txt <- readLines("_targets.R"); writeLines(sub("bump = 0)", "bump = 1)", txt, fixed = TRUE), "_targets.R") }')
ref <- NULL
for (l in names(layouts)) {
  if (is.null(layouts[[l]])) { message("skipping ", l, ": package or platform missing"); next }
  if (!tm_fits(160 * (3 + 2 * NP3), l)) next
  message(l)
  src <- paste(tm_prelude(NP3), helpers, sprintf('source("%s")', gsub("\\\\", "/", FMT)), layouts[[l]], sep = "\n")
  r <- tryCatch(tm_run("c11", src, makes = 4, between = between, after = collect), error = function(e) { message("  failed: ", conditionMessage(e)); NULL })
  if (is.null(r)) next
  if (!isTRUE(r$capped)) {
    if (is.null(ref)) { # the first three steps give the same values, the last changes those of one key only
      ref <- r$val; stopifnot(identical(ref[[1]], ref[[2]]), identical(ref[[1]], ref[[3]]), identical(which(ref[[1]] != ref[[4]]), 1L))
    }
    if (!isTRUE(all.equal(ref, r$val, tolerance = 1e-12))) { message("  values differ, rows not stored"); next }
  }
  peak <- if (isTRUE(r$capped)) r$peak_rss_mb else r$peak_by_make[1]
  tm_save(do.call(rbind, lapply(seq_along(steps), function(k) { r$peak_rss_mb <- if (k == 1) peak else NA; tm_row(steps[k], N, l, r, k, notes = sprintf("%d workers; 8 readers with 0.2 s of work each", NP3)) })), OUT)
}
