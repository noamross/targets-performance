# Wide, narrow, wide: a pipeline whose need for workers changes over time.
# Everything that differs between a computer and GitHub Actions comes from the environment:
#   TARGETS_STORE   local (default) or actions-cache
#   CREW_WORKERS    0 (default) runs in one process
#   SUBMIT          program that starts more workers; unset means local processes only
#   WIDTH, UNITS, NARROW_UNITS, MEGABYTES   size of the work
library(targets)
library(tarchetypes)
tar_source()
tar_source("../../stores/tar_repository_actions_cache.R")

env <- \(name, default) type.convert(Sys.getenv(name, default), as.is = TRUE)
shared_disk <- !nzchar(Sys.getenv("SUBMIT"))
in_cache <- env("TARGETS_STORE", "local") == "actions-cache"
where <- if (in_cache || shared_disk) "worker" else "main"

tar_option_set(
  repository = if (in_cache) tar_repository_actions_cache() else "local",
  storage = where,
  retrieval = where,
  format = "qs",
  controller = pipeline_controller(
    workers = env("CREW_WORKERS", "0"),
    submit = Sys.getenv("SUBMIT"),
    seconds_idle = env("SECONDS_IDLE", "60")
  )
)

width <- env("WIDTH", "4")
units <- env("UNITS", "2")
narrow_units <- env("NARROW_UNITS", "2")
megabytes <- env("MEGABYTES", "0.01")

tar_assign({
  first <- seq_len(width) |> tar_target()
  wide <- work(first, units, megabytes) |>
    tar_target(pattern = map(first), iteration = "list")
  narrow <- work(sum(lengths(wide)), narrow_units, 0.01) |> tar_target()
  second <- (seq_len(width) + length(narrow)) |> tar_target()
  wide_again <- work(second, units, megabytes) |>
    tar_target(pattern = map(second), iteration = "list")
  last <- sum(lengths(wide_again)) |> tar_target()
})
