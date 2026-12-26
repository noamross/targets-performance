# Shared by the smoke tests: run each named check, print one summary line.
# The line starts with "ok" only if every check passed.
rss_mb <- function() {
  status <- tryCatch(readLines("/proc/self/status"), error = \(e) character())
  peak <- sub("\\D+(\\d+) kB", "\\1", grep("^VmHWM", status, value = TRUE))
  if (length(peak)) round(as.numeric(peak) / 1024) else NA
}
run_checks <- function(checks, load_seconds) {
  failed <- character()
  for (name in names(checks)) {
    passed <- tryCatch(isTRUE(checks[[name]]()), error = \(e) {
      message(name, ": ", conditionMessage(e))
      FALSE
    })
    if (!passed) failed <- c(failed, name)
  }
  result <- if (length(failed)) paste0("FAIL:", paste(failed, collapse = "+")) else "ok"
  cat(sprintf("%s;checks=%d;load_s=%.2f;peak_mb=%s;R=%s\n", result,
              length(checks), load_seconds, rss_mb(), getRversion()))
}
