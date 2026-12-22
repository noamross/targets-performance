# Write the project for the blind test of the skill: a small taxi pipeline with planted problems, synthetic
# data and a built store, as a git repository. The agent under test gets this project and the skill, nothing
# else: problems.csv and results.csv must stay out of its sight.
# Usage, from the repo root so that the default library is used, as it will be by the agent:
#   Rscript bench/blind_test/make_project.R [dir=<new folder>] [n=700000]   (n: at least 20000)

needed <- c("targets", "tarchetypes", "dplyr", "tidyr", "ggplot2", "lubridate", "mgcv", "DBI", "duckdb", "data.table", "processx")
missing <- needed[!vapply(needed, requireNamespace, NA, quietly = TRUE)]
if (length(missing)) stop("install first: ", toString(missing), call. = FALSE)
args <- commandArgs(trailingOnly = TRUE)
kv <- function(key, default) {
  hit <- grep(paste0("^", key, "="), args, value = TRUE)
  if (length(hit)) sub("^[^=]+=", "", hit[[1]]) else default
}
dir <- kv("dir", file.path(dirname(tempdir()), format(Sys.time(), "taxi-%Y%m%d-%H%M%S")))
n <- as.numeric(kv("n", "700000"))
if (length(list.files(dir))) stop(dir, " is not empty", call. = FALSE)
dir.create(file.path(dir, "data"), recursive = TRUE)
stopifnot(file.copy(file.path("bench/blind_test/project", c("_targets.R", "R")), dir, recursive = TRUE))

set.seed(1)
trips <- data.frame(
  trip_id = seq_len(n),
  pickup = format(as.POSIXct("2023-01-01", tz = "UTC") + sort(stats::runif(n, 0, 730 * 86400)), "%Y-%m-%d %H:%M:%S"),
  zone = sprintf("Z%02d", sample(24, n, TRUE)), driver = sprintf("D%05d", sample(9000, n, TRUE)),
  distance = round(stats::rexp(n, 0.4), 2), passengers = sample(6, n, TRUE), payment = sample(c("card", "cash", "app"), n, TRUE))
trips$fare <- round(3 + 2.1 * trips$distance + stats::rnorm(n), 2)
trips$tip <- round(pmax(0, 0.12 * trips$fare + stats::rnorm(n)), 2)
trips$tolls <- round(stats::rbinom(n, 1, 0.1) * 6.5, 2)
trips$notes <- sprintf("pickup near gate %d, driver %s, ref %s", sample(400, n, TRUE), trips$driver, sample(n))
trips$vendor <- sample(c("A", "B"), n, TRUE)
data.table::fwrite(trips, file.path(dir, "data", "trips.csv"))

run <- function(command, ...) {
  res <- processx::run(command, c(...), wd = dir, error_on_status = FALSE)
  if (res$status) stop(command, " failed:\n", res$stderr, call. = FALSE)
}
writeLines(c("_targets/", "data/"), file.path(dir, ".gitignore"))
run("git", "init", "-q"); run("git", "add", ".")
run("git", "-c", "user.name=test", "-c", "user.email=test@example.org", "commit", "-qm", "taxi pipeline")
rscript <- file.path(R.home("bin"), if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript")
seconds <- system.time(run(rscript, "-e", "targets::tar_make(reporter = 'silent')"))[["elapsed"]]
cat(sprintf("project: %s\nfirst build: %.0f s\n", normalizePath(dir), seconds))
