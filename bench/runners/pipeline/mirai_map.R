# The wide, narrow, wide work without targets: one script, one mirai_map() per wide part.
# Locally it uses CREW_WORKERS processes; with SUBMIT set, it also asks for other runners.
library(mirai)
source("R/work.R")
env <- \(name, default) type.convert(Sys.getenv(name, default), as.is = TRUE)
workers <- env("CREW_WORKERS", "2")
width <- env("WIDTH", "4")
submit <- Sys.getenv("SUBMIT")

if (nzchar(submit)) {
  daemons(
    n = 1, # one job script, which asks for all workers at once
    url = "tls+tcp://127.0.0.1:5555",
    remote = cluster_config(
      command = submit,
      options = sprintf("#SBATCH --array=1-%d", workers)
    ),
    output = TRUE
  )
} else {
  daemons(workers)
}

# Tasks on a runner that disappears come back as a connection error, not as an R error.
lost <- \(x) is_error_value(x) && !is_mirai_error(x)
map_again <- function(x, f, ..., tries = 3) {
  out <- mirai_map(x, f, ...)[]
  for (try in seq_len(tries)) {
    again <- vapply(out, lost, TRUE)
    if (!any(again)) {
      break
    }
    message("running ", sum(again), " tasks again after losing a worker")
    out[again] <- mirai_map(x[again], f, ...)[]
  }
  stopifnot("some tasks failed" = !vapply(out, is_error_value, TRUE))
  out
}

part <- \(x, units, megabytes) work(x, units, megabytes, paste0("part_", x))
arguments <- list(
  units = env("UNITS", "2"),
  megabytes = env("MEGABYTES", "0.01")
)
wide <- map_again(seq_len(width), part, .args = arguments, work = work)
narrow <- work(1, env("NARROW_UNITS", "2"), 0.01, "narrow")
wide_again <- map_again(
  width + seq_len(width),
  part,
  .args = arguments,
  work = work
)
daemons(0)
cat("total bytes", sum(lengths(wide), lengths(wide_again)), "\n")
