# The cost of one small edit: one quick target is out of date among about 940 that are not.
# Run from bench/: Rscript run_capped.R targets_mech/c13_edit_loop.R
# Task (results/c13_edit_loop.csv): wall_s of one tar_make() call, median of 5 edits.
source("targets_mech/_tm.R")
OUT <- file.path(normalizePath("."), "targets_mech/results/c13_edit_loop.csv")
suppressPackageStartupMessages(library(targets))
home <- getwd(); d <- bench_scratch("c13"); unlink(list.files(d, full.names = TRUE, all.files = TRUE, no.. = TRUE), recursive = TRUE); setwd(d)
writeLines(c("library(targets)",
  'tar_option_set(format = "qs", packages = c("dplyr", "data.table"), controller = crew::crew_controller_local(workers = 2, seconds_idle = 10))',
  'k <- as.numeric(readLines("k.txt"))',
  "c(lapply(1:40, function(i) tar_target_raw(paste0('s', i), substitute(I + 0, list(I = i)))),",
  "  list(tar_target(ids, 1:900), tar_target(b, ids * 2, pattern = map(ids)), tar_target_raw('last', substitute(sum(b) + K, list(K = k)))))"), "_targets.R")
writeLines("0", "k.txt"); quiet <- function(e) invisible(utils::capture.output(e, type = "message"))
quiet(tar_make(reporter = "silent", use_crew = FALSE)); k <- 0
calls <- list(
  "tar_make() with a crew controller" = \() tar_make(reporter = "silent"),
  "tar_make(use_crew = FALSE)" = \() tar_make(reporter = "silent", use_crew = FALSE),
  "tar_make(last, use_crew = FALSE, shortcut = TRUE)" = \() tar_make(last, reporter = "silent", use_crew = FALSE, shortcut = TRUE),
  "tar_make(use_crew = FALSE, callr_function = NULL)" = \() tar_make(reporter = "silent", use_crew = FALSE, callr_function = NULL))
rows <- lapply(names(calls), function(m) {
  s <- vapply(1:5, function(i) { k <<- k + 1; writeLines(as.character(k), "k.txt"); system.time(quiet(calls[[m]]()))[["elapsed"]] }, 0)
  p <- tar_progress()$progress; done <- sum(p == "completed"); stopifnot(done == 1L, tar_read(last) == 810900 + k)
  message(sprintf("%-52s %.2f s", m, stats::median(s)))
  data.frame(topic = "targets_mech", task = "one changed target among 940", n = 942, method = m, wall_s = stats::median(s), completed = done, skipped = sum(p == "skipped"),
    notes = "median of 5 edits; dplyr and data.table attached for every target", packages = pkg_versions(c("targets", "crew")))
})
setwd(home); write_result(cbind(do.call(rbind, rows), bench_env()), OUT); unlink(d, recursive = TRUE)
