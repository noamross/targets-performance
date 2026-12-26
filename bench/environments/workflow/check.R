# Run the pipeline in the working directory, verify results, then confirm that a
# second run skips everything. Prints one line: WF|renderer|nproc|status|seconds|detail
renderer <- Sys.getenv("WF_RENDERER", "quarto")
nproc <- Sys.getenv("NPROC", "1")
in_process <- nzchar(Sys.getenv("WF_IN_PROCESS"))
make <- function() {
  if (in_process) targets::tar_make(callr_function = NULL, reporter = "silent") else targets::tar_make(reporter = "silent")
}
start <- proc.time()[["elapsed"]]
detail <- tryCatch({
  suppressMessages(make())
  seconds <- proc.time()[["elapsed"]] - start
  library(targets)
  stopifnot(sum(tar_read(species_summary)$n) == 344, nrow(tar_read(species_fit)) == 3)
  workers <- length(unique(tar_read(species_fit)$pid))
  if (as.integer(nproc) > 1) stopifnot("branches ran in one process" = workers > 1)
  if (renderer != "none") {
    html <- paste(readLines("report.html", warn = FALSE), collapse = " ")
    stopifnot(
      "report lacks the computed total" = grepl("total: *(<span[^>]*>)?344", html),
      "report lacks the figure" = grepl("<img|<figure", html),
      "species reports missing" = all(file.exists(paste0(c("Adelie", "Gentoo", "Chinstrap"), ".html"))),
      "parameter ignored" = grepl("report for *(<span[^>]*>)?Gentoo", paste(readLines("Gentoo.html", warn = FALSE), collapse = " "))
    )
  }
  suppressMessages(make())
  rerun <- subset(tar_progress(), progress != "skipped")
  stopifnot("second run was not all skipped" = nrow(rerun) == 0)
  sprintf("ok|%.1f|%d worker processes, rerun all skipped", seconds, workers)
}, error = \(e) {
  sprintf("fail|%.1f|%s", proc.time()[["elapsed"]] - start, substr(gsub("[|\r\n]+", " ", conditionMessage(e)), 1, 220))
})
cat("WF|", renderer, "|", nproc, "|", detail, "\n", sep = "")
