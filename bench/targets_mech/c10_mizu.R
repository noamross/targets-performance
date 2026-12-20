# Parallel work inside one target: mizu (shared-memory pool) against lapply,
# mirai, PSOCK clusters and forking, on one machine.
# Run from bench/: Rscript run_capped.R targets_mech/c10_mizu.R
# Tasks (results/c10_mizu.csv, median_s per method):
#   pool_start       start W workers, run W trivial tasks, stop
#   map_tiny         N elements of a few microseconds each
#   map_medium       M elements of a few milliseconds each
#   map_skewed       M elements whose cost grows with the index (static chunks are unbalanced)
#   map_bigconst     K tasks that each scan one big data frame
#   in_target_*      N_T tiny elements inside one target, in the main process and on a crew worker
source("targets_mech/_tm.R")
if (!requireNamespace("mizu", quietly = TRUE)) { message("skipping c10: mizu not installed"); quit(save = "no") }
OUT <- "targets_mech/results/c10_mizu.csv"
PKGS <- c("mizu", "mirai", "mori", "targets", "crew")
UNIX <- .Platform$OS.type == "unix"
W <- np_cap(4)
N <- 1e5L; N_T <- 5e5L; M <- 240L; K <- 16L; BIG_ROWS <- 2.5e5L; REPS <- 5L

tiny <- function(i) sum(sqrt(seq_len(200) + i))
medium <- function(i) sum(sqrt(seq_len(1e6) + i))
skewed <- function(i) { s <- 0; for (k in seq_len(round(40 * (i / 240)^3))) s <- s + sum(sqrt(seq_len(1e5) + i)); s }
from_big <- function(i, big) { s <- 0; for (col in big) s <- s + sum(sqrt(col + i)); s }
from_big_global <- function(i) { s <- 0; for (col in big) s <- s + sum(sqrt(col + i)); s }
chunks <- function(x, k) unname(split(x, cut(seq_along(x), k, labels = FALSE)))

rows <- list()
# Time f() `reps` times; keep the median and whether the value equals `ref`.
add <- function(task, n, method, f, ref = NULL, reps = REPS, notes = "") {
  val <- NULL
  message(sprintf("%s / %s", task, method))  # so a killed run's log shows where it stopped
  s <- tryCatch(vapply(seq_len(reps), \(k) system.time(val <<- f())[["elapsed"]], 0), error = function(e) conditionMessage(e))
  failed <- is.character(s)
  if (failed) message(sprintf("  %s / %s failed: %s", task, method, s))
  rows[[length(rows) + 1]] <<- data.frame(topic = "targets_mech", task = task, n = n, method = method,
    median_s = if (failed) NA_real_ else stats::median(s), n_itr = reps, workers = W,
    identical_to_ref = if (failed || is.null(ref)) NA else identical(ref, val),
    notes = if (failed) paste("failed:", substr(s, 1, 150)) else notes, packages = pkg_versions(PKGS))
  invisible(val)
}

# Rows are written after every section, so a failure or timeout later keeps them.
save_rows <- function() {
  out <- do.call(rbind, rows)
  best <- ave(out$median_s, out$task, FUN = function(v) if (all(is.na(v))) NA_real_ else min(v, na.rm = TRUE))
  out$ratio_to_fastest <- out$median_s / best
  write_result(cbind(out, bench_env()), OUT)
  invisible(out)
}
# A mizu map that cannot hang the suite: a timeout is an error, so add() stops
# repeating and records the method as failed.
mcollect <- function(m) {
  r <- mizu::mizu_collect(m, timeout = 300)
  if (mizu::mizu_is_sentinel(r)) stop("mizu map did not finish in 300 s")
  r
}

# --- pool_start: start + W trivial tasks + stop -----------------------------
add("pool_start", W, "mizu_pool", \() { p <- mizu::mizu_pool(n_workers = W); on.exit(mizu::mizu_pool_stop(p)); mcollect(mizu::mizu_map(p, seq_len(W), \(i) i)) }, reps = 3L)
add("pool_start", W, "mirai daemons", \() { mirai::daemons(W); on.exit(mirai::daemons(0)); mirai::mirai_map(seq_len(W), \(i) i)[] }, reps = 3L)
add("pool_start", W, "parallel PSOCK cluster", \() { cl <- parallel::makePSOCKcluster(W); on.exit(parallel::stopCluster(cl)); parallel::parLapply(cl, seq_len(W), \(i) i) }, reps = 3L)
save_rows()

# --- maps on pools that are already running ---------------------------------
# Fresh pools per section: worker heaps grow with use, and three used pools at
# once do not fit the memory cap. A section whose pools fail to start is
# skipped (logged), not fatal.
p <- cl <- NULL
pools_up <- function() {
  p <<- mizu::mizu_pool(n_workers = W)
  mirai::daemons(W)
  cl <<- parallel::makePSOCKcluster(W)
  invisible(mirai::mirai_map(seq_len(W), \(i) i)[])
}
pools_down <- function() {
  try(parallel::stopCluster(cl), silent = TRUE); try(mirai::daemons(0), silent = TRUE); try(mizu::mizu_pool_stop(p), silent = TRUE)
  p <<- cl <<- NULL; invisible(gc())
}
section <- function(name, body) {
  up <- tryCatch({ pools_up(); TRUE }, error = function(e) { message(sprintf("skipping %s: pools did not start: %s", name, conditionMessage(e))); FALSE })
  if (up) tryCatch(body(), error = function(e) message(sprintf("%s stopped early: %s", name, conditionMessage(e))))
  pools_down()
  save_rows()
}

section("map_medium", function() {
  x <- seq_len(M)
  ref <- add("map_medium", M, "lapply (serial)", \() vapply(x, medium, 0), reps = 3L)
  add("map_medium", M, "mizu_map .template", \() mcollect(mizu::mizu_map(p, x, medium, .template = numeric(1))), ref)
  add("map_medium", M, "mirai_map", \() unlist(mirai::mirai_map(x, medium)[]), ref)
  add("map_medium", M, "parLapply (PSOCK, chunked)", \() unlist(parallel::parLapply(cl, x, medium)), ref)
  if (UNIX) add("map_medium", M, "mclapply (fork)", \() unlist(parallel::mclapply(x, medium, mc.cores = W)), ref)
})

section("map_skewed", function() {
  x <- seq_len(M)
  ref <- add("map_skewed", M, "lapply (serial)", \() vapply(x, skewed, 0), reps = 3L)
  add("map_skewed", M, "mizu_map .template", \() mcollect(mizu::mizu_map(p, x, skewed, .template = numeric(1))), ref)
  add("map_skewed", M, "mirai_map", \() unlist(mirai::mirai_map(x, skewed)[]), ref)
  add("map_skewed", M, "mirai_map over W chunks", \() unlist(mirai::mirai_map(chunks(x, W), \(ch, f) vapply(ch, f, 0), .args = list(f = skewed))[]), ref)
  add("map_skewed", M, "parLapply (PSOCK, chunked)", \() unlist(parallel::parLapply(cl, x, skewed)), ref)
  add("map_skewed", M, "parLapplyLB (PSOCK, load-balanced)", \() unlist(parallel::parLapplyLB(cl, x, skewed)), ref)
  if (UNIX) add("map_skewed", M, "mclapply (fork)", \() unlist(parallel::mclapply(x, skewed, mc.cores = W)), ref)
})

# Big input: one section per group of methods, so workers that hold copies of
# the data are gone before the next group starts.
big_mb <- BIG_ROWS * 10 * 8 / 2^20
if (fits(big_mb, 3 * W + 4)) {
  set.seed(1)
  big <- as.data.frame(matrix(runif(BIG_ROWS * 10L), ncol = 10L))
  x <- seq_len(K); n_mb <- round(big_mb)
  note <- sprintf("%d tasks; data frame of %d MB sent with each call (not cached on workers between repetitions)", K, n_mb)
  ref <- add("map_bigconst", n_mb, "lapply (serial)", \() vapply(x, from_big, 0, big = big), reps = 3L, notes = note)
  section("map_bigconst (mizu, copy per task)", function() {
    if (UNIX) add("map_bigconst", n_mb, "mclapply (fork)", \() unlist(parallel::mclapply(x, from_big, big = big, mc.cores = W)), ref, notes = note)
    add("map_bigconst", n_mb, "mizu_map constant", \() mcollect(mizu::mizu_map(p, x, from_big, big = big, .template = numeric(1))), ref, notes = note)
    add("map_bigconst", n_mb, "mirai_map .args (copy per task)", \() unlist(mirai::mirai_map(x, from_big, .args = list(big = big))[]), ref, reps = 3L, notes = note)
  })
  section("map_bigconst (copy per worker)", function() {
    add("map_bigconst", n_mb, "mirai everywhere + mirai_map (copy per worker)", \() { mirai::everywhere({}, big = big); unlist(mirai::mirai_map(x, from_big_global)[]) }, ref, reps = 3L, notes = note)
  })
  if (requireNamespace("mori", quietly = TRUE)) section("map_bigconst (mori)", function() {
    add("map_bigconst", n_mb, "mori::share + mirai_map", \() { sb <- mori::share(big); unlist(mirai::mirai_map(x, from_big, .args = list(big = sb))[]) }, ref, reps = 3L, notes = note)
  })
  section("map_bigconst (PSOCK)", function() {
    add("map_bigconst", n_mb, "clusterExport + parLapply (copy per worker)", \() { parallel::clusterExport(cl, "big"); unlist(parallel::parLapply(cl, x, from_big_global)) }, ref, reps = 3L, notes = note)
  })
  rm(big); invisible(gc())
} else message("skipping map_bigconst: memory budget too small")

# Last: 1e5 mirai tasks leave the main process several hundred MB larger.
# In every section the fork row runs before the rows that grow the main
# process: each forked child shares the parent's pages, and the process-tree
# RSS that the memory cap watches counts them once per child (the linux-arm64
# runner was killed at 5.8 GB that way, run 50683189413).
section("map_tiny", function() {
  x <- seq_len(N)
  ref <- add("map_tiny", N, "lapply (serial)", \() vapply(x, tiny, 0))
  if (UNIX) add("map_tiny", N, "mclapply (fork)", \() unlist(parallel::mclapply(x, tiny, mc.cores = W)), ref)
  add("map_tiny", N, "mizu_map .template", \() mcollect(mizu::mizu_map(p, x, tiny, .template = numeric(1))), ref)
  add("map_tiny", N, "mizu_map list", \() unlist(mcollect(mizu::mizu_map(p, x, tiny))), ref)
  add("map_tiny", N, "mirai_map", \() unlist(mirai::mirai_map(x, tiny)[]), ref, reps = 1L, notes = "1 repetition (slow); others 5")
  add("map_tiny", N, "mirai_map over W chunks", \() unlist(mirai::mirai_map(chunks(x, W), \(ch, f) vapply(ch, f, 0), .args = list(f = tiny))[]), ref)
  add("map_tiny", N, "parLapply (PSOCK, chunked)", \() unlist(parallel::parLapply(cl, x, tiny)), ref)
})

# --- inside a target ---------------------------------------------------------
# One pipeline per inner framework, so a framework that hangs inside a crew
# worker costs one timeout and not the other rows.
pipe <- function(crew, inner) paste(
  tm_prelude(nproc = 1, crew = crew),
  "tiny <- function(i) sum(sqrt(seq_len(200) + i))",
  sprintf("W <- %dL; X <- seq_len(%dL)", W, N_T),
  "via_mizu <- function(x, w) { p <- mizu::mizu_pool(n_workers = w); on.exit(mizu::mizu_pool_stop(p)); mizu::mizu_collect(mizu::mizu_map(p, x, tiny, .template = numeric(1))) }",
  "via_mirai <- function(x, w) { mirai::daemons(w, .compute = 'inner'); on.exit(mirai::daemons(0, .compute = 'inner')); ch <- unname(split(x, cut(seq_along(x), w, labels = FALSE))); unlist(mirai::mirai_map(ch, function(ch, f) vapply(ch, f, 0), .args = list(f = tiny), .compute = 'inner')[]) }",
  "list(tar_target(t_lapply, vapply(X, tiny, 0)),",
  sprintf("  tar_target(t_inner, via_%s(X, W)))", inner), sep = "\n")
after <- "res$same <- identical(targets::tar_read(t_lapply), targets::tar_read(t_inner))"
for (crew in c(FALSE, TRUE)) for (inner in c("mizu", "mirai")) {
  task <- if (crew) "in_target_crew_worker" else "in_target_main"
  method <- c(mizu = "mizu pool in target", mirai = "mirai daemons in target, W chunks")[[inner]]
  r <- tryCatch(tm_run(paste0("c10_", inner, crew), pipe(crew, inner), after = after, timeout = 180), error = function(e) conditionMessage(e))
  sec <- function(nm) if (is.character(r)) NA_real_ else r$meta$seconds[r$meta$name == nm]
  err <- if (is.character(r)) substr(r, 1, 150) else { e <- r$meta$error[r$meta$name == "t_inner"]; if (length(e) != 1) "target t_inner has no metadata row" else if (!is.na(e) && nzchar(e)) substr(e, 1, 150) else "" }
  one <- function(method, s, same, notes) data.frame(topic = "targets_mech", task = task, n = N_T, method = method, median_s = s, n_itr = 1L, workers = W,
    identical_to_ref = same, notes = notes, packages = pkg_versions(PKGS))
  if (inner == "mizu") rows[[length(rows) + 1]] <- one("lapply (serial)", sec("t_lapply"), NA, "target seconds from tar_meta")
  rows[[length(rows) + 1]] <- one(method, if (nzchar(err)) NA_real_ else sec("t_inner"), if (is.character(r) || nzchar(err)) NA else isTRUE(r$same),
    if (nzchar(err)) paste("failed:", err) else "target seconds from tar_meta; includes starting and stopping the inner pool")
}

out <- save_rows()
print(out[, c("task", "n", "method", "median_s", "ratio_to_fastest", "identical_to_ref", "notes")], row.names = FALSE, right = FALSE)
