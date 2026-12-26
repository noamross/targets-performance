# A pipeline for measuring how to keep results between runs: many small and a few large ones.
#   KEEP         folder: all results stay in _targets/; cas: all go to the GitHub Actions cache,
#                one entry each; mix: only the large ones do
#   SMALL, LARGE, LARGE_MB   number of small (10 kB) and large results, and size of the large ones
#   EARLY, LATE  a new value makes one branch of each kind, or only the last step, out of date
library(targets)
tar_source("../tar_repository_actions_cache.R")
env <- \(name, default) type.convert(Sys.getenv(name, default), as.is = TRUE)
keep <- env("KEEP", "folder")
cas <- tar_repository_actions_cache(prefix = Sys.getenv("CAS_PREFIX", "keep-"))
small_mb <- 0.01
large_mb <- env("LARGE_MB", "1")
early <- env("EARLY", "0")
late <- env("LATE", "0")

rows <- \(n, early) {
  data.frame(row = seq_len(n), version = c(early, rep(0, n - 1)))
}
bytes <- \(row, megabytes) openssl::rand_bytes(megabytes * 1e6)

tar_option_set(format = "qs", iteration = "list")
list(
  tar_target(small_rows, rows(env("SMALL", "3"), early), iteration = "vector"),
  tar_target(
    small,
    bytes(small_rows, small_mb),
    pattern = map(small_rows),
    repository = if (keep == "cas") cas else "local"
  ),
  tar_target(large_rows, rows(env("LARGE", "2"), early), iteration = "vector"),
  tar_target(
    large,
    bytes(large_rows, large_mb),
    pattern = map(large_rows),
    repository = if (keep == "folder") "local" else cas
  ),
  tar_target(total, sum(lengths(small)) + sum(lengths(large))),
  tar_target(report, paste(total, "bytes, edition", late))
)
