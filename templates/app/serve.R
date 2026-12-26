# Usage: Rscript serve.R [api|app]
# Without an argument, the environment variable SERVE chooses, then "api".
what <- c(commandArgs(trailingOnly = TRUE), Sys.getenv("SERVE", "api"))[[1]]
stopifnot(what %in% c("api", "app"))
port <- as.integer(Sys.getenv("PORT", "8080"))
# Each worker is one more R process, and runs one slow task at a time.
mirai::daemons(as.integer(Sys.getenv("WORKERS", "2")))

if (what == "api") {
  plumber::pr("api.R") |>
    plumber::pr_run(host = "0.0.0.0", port = port, docs = FALSE)
} else {
  shiny::runApp("app.R", host = "0.0.0.0", port = port, launch.browser = FALSE)
}
