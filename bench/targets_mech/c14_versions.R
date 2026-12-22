# What reruns after an edit, and when going back and forth between versions of the code (git branches, reverts, worktrees)?
# Run from bench/: Rscript run_capped.R targets_mech/c14_versions.R
# Tasks (results/c14_versions.csv, wall_s of tar_make() and `completed` = targets that ran). Version 2 changes the
# second of four targets of 0.5 s each. "in git" = _targets/meta/meta is saved and restored with each version, as
# git does when the file is committed. No git repository is made. CAS = tar_repository_cas_local().
source("targets_mech/_tm.R")
OUT <- file.path(normalizePath("."), "targets_mech/results/c14_versions.csv")
suppressPackageStartupMessages(library(targets))
home <- getwd(); base <- bench_scratch("c14"); unlink(list.files(base, full.names = TRUE, all.files = TRUE, no.. = TRUE), recursive = TRUE)
quiet <- function(e) invisible(utils::capture.output(e, type = "message"))
make <- function() { t <- system.time(quiet(tar_make(reporter = "silent")))[["elapsed"]]; p <- tar_progress()$progress; list(s = t, ran = sum(p == "completed"), kept = sum(p == "skipped")) }
save <- function(task, method, r, n, notes = "") {
  message(sprintf("%-46s %-46s ran %2d, kept %2d, %.1f s", task, method, r$ran, r$kept, r$s))
  write_result(cbind(data.frame(topic = "targets_mech", task = task, n = n, method = method, wall_s = r$s, completed = r$ran, skipped = r$kept,
    notes = notes, packages = pkg_versions(c("targets", "nanoparquet"))), bench_env()), OUT)
}
in_dir <- function(name, code) { d <- file.path(base, name); dir.create(d, recursive = TRUE); setwd(d); on.exit(setwd(home)); code }
meta <- "_targets/meta/meta"

# 1. Four targets in a row; version 2 changes the second
chain <- function(k, cas) writeLines(c("library(targets)", sprintf("tar_option_set(format = 'qs'%s)", if (cas) sprintf(", repository = tar_repository_cas_local('%s')", cas_dir) else ""),
  "slow <- function(x) { Sys.sleep(0.5); x }",
  sprintf("list(tar_target(raw, slow(runif(1e5))), tar_target(clean, slow(raw * %d)), tar_target(model, slow(summary(clean))), tar_target(report, slow(paste('mean', model[['Mean']]))))", k)), "_targets.R")
for (cas in c(FALSE, TRUE)) for (tracked in c(FALSE, TRUE)) in_dir(sprintf("chain-%s-%s", cas, tracked), {
  cas_dir <- gsub("\\\\", "/", file.path(getwd(), "cas")); r <- NULL
  for (k in c(1, 2, 1)) {
    if (tracked && file.exists(sprintf("meta%d", k))) file.copy(sprintf("meta%d", k), meta, overwrite = TRUE)
    chain(k, cas); r <- make(); if (tracked) file.copy(meta, sprintf("meta%d", k), overwrite = TRUE)
  }
  save("switch back to an earlier version", paste0(if (cas) "CAS" else "default store", if (tracked) " + metadata in git"), r, 4)
})

# 2. A second checkout of the same code (git worktree)
for (how in c("empty store", "copied store", "shared CAS + metadata in git")) in_dir(paste0("tree-", sub(" .*", "", how)), {
  cas_dir <- gsub("\\\\", "/", file.path(getwd(), "cas")); dir.create("a"); dir.create("b"); setwd("a"); chain(1, grepl("CAS", how)); make(); setwd("../b"); chain(1, grepl("CAS", how))
  if (how == "copied store") file.copy("../a/_targets", ".", recursive = TRUE, copy.date = TRUE)
  if (grepl("CAS", how)) { dir.create("_targets/meta", recursive = TRUE); file.copy(file.path("../a", meta), meta) }
  r <- make(); save("first build in a second checkout", how, r, 4)
})

# 3. One big parquet file with 12 readers; both versions write it with different content
if (requireNamespace("nanoparquet", quietly = TRUE)) {
  shared <- function(k, target) writeLines(c("library(targets)", sprintf("tar_option_set(format = 'qs', repository = tar_repository_cas_local('%s'))", cas_dir),
    "write_big <- function(path) {", sprintf("  Sys.sleep(1); set.seed(1); d <- data.frame(key = rep(1:12, each = 5e4), a = %d, b = runif(6e5), c = runif(6e5))", k),
    "  tmp <- tempfile(tmpdir = '.', fileext = '.parquet'); nanoparquet::write_parquet(d, tmp)",
    "  if (is.null(path)) path <- sprintf('big-%s.parquet', substr(tools::md5sum(tmp), 1, 12)); file.rename(tmp, path); path }",
    "read_key <- function(path, k) { d <- nanoparquet::read_parquet(path, col_select = c('key', 'a')); sum(d$a[d$key == k]) }",
    "list(", paste0(target, ","), paste(sprintf("tar_target(r%d, read_key(big_file, %d))", 1:12, 1:12), collapse = ",\n"), ")"), "_targets.R")
  targets_for <- c("file target in the CAS" = "tar_target(big_file, write_big('big.parquet'), format = 'file')",
    "local file, one fixed name" = "tar_target(big_file, write_big('big.parquet'), format = 'file', repository = 'local')",
    "local file, content hash in its name" = "tar_target(big_file, write_big(NULL), format = 'file', repository = 'local')")
  for (m in names(targets_for)) in_dir(paste0("pq-", match(m, names(targets_for))), {
    cas_dir <- gsub("\\\\", "/", file.path(getwd(), "cas")); r <- NULL
    for (k in c(1, 2, 1)) { if (file.exists(sprintf("meta%d", k))) file.copy(sprintf("meta%d", k), meta, overwrite = TRUE); shared(k, targets_for[[m]]); r <- make(); file.copy(meta, sprintf("meta%d", k), overwrite = TRUE) }
    stopifnot(all(vapply(1:12, \(i) tar_read_raw(paste0("r", i)), 0) == 5e4))
    save("switch back, one parquet file with 12 readers", m, r, 13, notes = "other targets in a CAS, metadata in git")
  })
}
# 4. How far an edit spreads
in_dir("same", {
  cas_dir <- ""; chain(1, FALSE); make(); writeLines(sub("slow(raw * 1)", "slow(raw * 1 + 0)", readLines("_targets.R"), fixed = TRUE), "_targets.R"); r <- make()
  save("a step is edited, its result stays the same", "4 steps in a row, edit the second", r, 4)
})
spread <- function(k, steps) writeLines(c("library(targets)", sprintf("make_table <- function() data.frame(id = 1:10, x = 1:10, note = 'v%d')", k), sprintf("list(tar_target(big, make_table()), %s)", steps)), "_targets.R")
layouts <- c("3 steps take the whole table" = "tar_target(m1, sum(big$x)), tar_target(m2, mean(big$x)), tar_target(m3, max(big$x))",
  "a small step picks the column first" = "tar_target(xs, big$x), tar_target(m1, sum(xs)), tar_target(m2, mean(xs)), tar_target(m3, max(xs))")
for (m in names(layouts)) in_dir(paste0("spread-", match(m, names(layouts))), {
  spread(1, layouts[[m]]); make(); spread(2, layouts[[m]]); r <- make(); save("a column that no step uses changes", m, r, r$ran + r$kept)
})
# 5. A comment is added to the file with the functions that three targets use
defined <- c("each function on its own" = "add <- function(x) x + 1", "functions in a list" = "tools <- list(add = function(x) x + 1)",
  "functions in an R6 class" = "Tools <- R6::R6Class('Tools', public = list(add = function(x) x + 1))")
used <- c("add(%d)", "tools$add(%d)", "Tools$new()$add(%d)")
for (i in seq_along(defined)) in_dir(paste0("comment-", i), {
  dir.create("R"); writeLines(defined[[i]], "R/tools.R")
  writeLines(c("library(targets); tar_source()", sprintf("list(%s)", paste(sprintf("tar_target(t%d, %s)", 1:3, sprintf(used[i], 1:3)), collapse = ", "))), "_targets.R")
  make(); cat("# a comment\n", file = "R/tools.R", append = TRUE); r <- make(); save("a comment is added to the file of the functions", names(defined)[i], r, 3)
})
setwd(home); unlink(base, recursive = TRUE)
