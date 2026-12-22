# Branches that map over a few keys and each filter one big table: which process reads the table, and what does it cost?
# Run from bench/: Rscript run_capped.R targets_mech/c12_keys_filter.R
# Task (results/c12_keys_filter.csv): wall_s of the build of the 12 branches; the table is built before the clock starts.
# `loads` counts reads of the whole table. With the default retrieval = "auto" the main process does them, one per
# branch, because the pattern maps over an ordinary target (the keys).
source("targets_mech/_tm.R")
OUT <- "targets_mech/results/c12_keys_filter.csv"; N <- 1.2e6; B <- 12L
helpers <- sprintf('
make_big <- function() { set.seed(1); n <- %d; data.frame(id = seq_len(n), key = rep(1:%d, length.out = n), a = runif(n), b = runif(n), name = sprintf("person %%06d", sample(2e5, n, TRUE)), note = sprintf("note number %%d", sample(n))) }
read_key <- function(f, k) { con <- DBI::dbConnect(duckdb::duckdb(shared_home = FALSE)); on.exit(DBI::dbDisconnect(con, shutdown = TRUE)); DBI::dbExecute(con, "SET threads = 1"); DBI::dbGetQuery(con, sprintf("SELECT key, a FROM \'%%s\' WHERE key = %%d", f, k)) }
', as.integer(N), B)
whole <- function(retr) sprintf('list(tar_target(big, make_big(), format = fmt_logged), tar_target(keys, 1:%d), tar_target(part, { d <- big[big$key == keys, c("key", "a")]; Sys.sleep(0.2); sum(d$a) }, pattern = map(keys)%s))', B, retr)
layouts <- list(
  "whole table, default retrieval" = whole(""),
  "whole table, retrieval = \"worker\"" = whole(', retrieval = "worker"'),
  "one parquet file, each branch reads its key" = sprintf('list(tar_target(big, { nanoparquet::write_parquet(make_big(), "big.parquet"); "big.parquet" }, format = "file"), tar_target(keys, 1:%d), tar_target(part, { d <- read_key(big, keys); Sys.sleep(0.2); sum(d$a) }, pattern = map(keys)))', B))
ref <- NULL
for (l in names(layouts)) {
  if (!tm_fits(150 * (3 + 2 * NP3), l)) next
  message(l)
  r <- tryCatch(tm_run("c12", paste(tm_prelude(NP3), helpers, layouts[[l]], sep = "\n"), makes = 2, names1 = "big,keys",
    after = "res$val <- sum(tar_read(part))"), error = function(e) { message("  failed: ", conditionMessage(e)); NULL })
  if (is.null(r)) next
  if (!isTRUE(r$capped)) {
    if (is.null(ref)) ref <- r$val
    if (!isTRUE(all.equal(ref, r$val))) { message("  values differ, row not stored"); next }
    r$peak_rss_mb <- r$peak_by_make[2]
    second <- sub(".*make: ", "", r$ops); r$loads <- if (grepl("R=", second)) as.integer(sub(".*R=([0-9]+).*", "\\1", second)) else 0L
  }
  tm_save(tm_row("12 branches, each filters one big table by key", N, l, r, k = 2L, notes = sprintf("%d workers", NP3)), OUT)
}
