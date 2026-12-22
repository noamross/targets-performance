# Run every test in an R session of its own: one line per test, the last lines of output for a failure.
# From bench/: Rscript tests/run_all.R [pattern]   (pattern: a regular expression on the file names)
pattern <- commandArgs(trailingOnly = TRUE)
tests <- list.files("tests", "^test_.*\\.R$", full.names = TRUE)
if (length(pattern)) tests <- grep(pattern[1], tests, value = TRUE)
if (!length(tests)) stop("no tests found; run this from bench/", call. = FALSE)
rscript <- file.path(R.home("bin"), if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript")
failed <- 0
for (test in tests) {
  seconds <- system.time(run <- processx::run(rscript, test, error_on_status = FALSE, stderr_to_stdout = TRUE))[["elapsed"]]
  cat(sprintf("%-28s %s (%.0f s)\n", basename(test), if (run$status) "FAILED" else "ok", seconds))
  if (run$status) {
    failed <- failed + 1
    cat(paste0("    ", utils::tail(strsplit(run$stdout, "\n")[[1]], 15), "\n"), sep = "")
  }
}
if (failed) stop(failed, " of ", length(tests), " tests failed", call. = FALSE)
