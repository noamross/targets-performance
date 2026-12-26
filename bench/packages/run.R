# Run the examples of one shard of packages, each package in its own R process.
# Usage: Rscript run.R <examples.rds> <shard> <shards>     run from the repository root
args <- commandArgs(TRUE)
examples <- readRDS(args[[1]])
packages <- readLines("bench/install/sets/matrix.txt")
mine <- packages[seq_along(packages) %% as.integer(args[[3]]) == as.integer(args[[2]]) - 1]
file <- normalizePath(args[[1]])
topics_r <- normalizePath("bench/packages/topics.R")

run <- function(package, topics, timeout) {
  dir <- tempfile("ex")
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE))
  code <- sprintf(
    "setwd('%s'); source('%s'); run_topics('%s', readRDS('%s')[['%s']][%s])",
    dir, topics_r, package, file, package, paste(deparse(topics), collapse = "")
  )
  out <- suppressWarnings(system2(
    file.path(R.home("bin"), "Rscript"), c("-e", shQuote(code)), stdout = TRUE, stderr = FALSE, timeout = timeout
  ))
  grep("^EX\\|", out, value = TRUE, useBytes = TRUE)
}
topic_of <- function(out) vapply(strsplit(out, "|", fixed = TRUE), `[`, "", 3)
lost <- function(package, topic) sprintf("EX|%s|%s|fail||crashed or ran out of time", package, topic)

one <- function(package) {
  topics <- names(examples[[package]])
  out <- run(package, topics, 150)
  if (!"(load)" %in% topic_of(out)) return(lost(package, "(load)"))
  if (any(grepl("|(load)|fail", out, fixed = TRUE))) return(out)
  # A crash or a hang takes the later topics with it, so give each of those its own process.
  for (topic in setdiff(topics, topic_of(out))) {
    again <- run(package, topic, 45)
    again <- again[topic_of(again) == topic]
    out <- c(out, if (length(again)) again else lost(package, topic))
  }
  out
}
done <- parallel::mclapply(mine, one, mc.cores = parallel::detectCores(), mc.preschedule = FALSE)
writeLines(unlist(done))
