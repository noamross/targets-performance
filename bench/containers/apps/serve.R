# Usage: Rscript serve.R <plumber|plumber2|shiny> <port>
args <- commandArgs(trailingOnly = TRUE)
app <- args[[1]]
port <- as.integer(args[[2]])
here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)))
file <- file.path(here, paste0(app, ".R"))
switch(app,
  plumber = plumber::pr_run(plumber::pr(file), host = "0.0.0.0", port = port, docs = FALSE, quiet = TRUE),
  plumber2 = plumber2::api_run(plumber2::api(file, host = "0.0.0.0", port = port), silent = TRUE),
  shiny = shiny::runApp(source(file, local = TRUE)$value, host = "0.0.0.0", port = port, launch.browser = FALSE)
)
