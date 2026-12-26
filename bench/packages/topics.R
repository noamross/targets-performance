# Run the examples of one package in this R session. Works in native R and in webR.
# Prints EX|package|topic|ok or fail|seconds|error. The topic "(load)" is library(package), with the
# version that is installed in place of the error.
run_topics <- function(package, topics, limit = 20, load_limit = 80) {
  options(device = \(...) grDevices::pdf(NULL), warn = -1, browser = "true", menu.graphics = FALSE)
  report <- function(topic, code) {
    start <- proc.time()[["elapsed"]]
    error <- tryCatch({
      setTimeLimit(elapsed = if (topic == "(load)") load_limit else limit, transient = TRUE)
      utils::capture.output(suppressMessages(code()))
      ""
    }, error = \(e) gsub("[|[:space:]]+", " ", paste(conditionMessage(e), collapse = " ")))
    setTimeLimit()
    while (grDevices::dev.cur() > 1) grDevices::dev.off()
    note <- if (topic == "(load)" && !nzchar(error)) format(utils::packageVersion(package)) else substr(error, 1, 160)
    cat(sprintf("EX|%s|%s|%s|%.1f|%s\n", package, topic, if (nzchar(error)) "fail" else "ok",
                proc.time()[["elapsed"]] - start, note))
    !nzchar(error)
  }
  if (!report("(load)", \() library(package, character.only = TRUE))) return(invisible())
  for (topic in names(topics)) {
    report(topic, \() eval(parse(text = topics[[topic]]), new.env(parent = globalenv())))
  }
}
