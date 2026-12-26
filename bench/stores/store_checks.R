# How targets treats content-addressed stores. Runs on one computer, in temporary folders.
#   1. Does a pipeline start over when `repository` changes from such a store to "local",
#      or when one and the same store looks in another folder?
#   2. Does a target survive when a new object becomes visible only on the second look?
# Run in gha-parallel/: Rscript experiments/store_checks.R
# Writes results/store_checks.csv. Needs targets and withr.
library(targets)

run_in_new_folder <- function(script, code) {
  withr::local_dir(withr::local_tempdir())
  writeLines(script, "_targets.R")
  code()
}
make <- function(...) {
  withr::local_envvar(...)
  tryCatch(
    {
      tar_make(reporter = "silent", callr_arguments = list(stderr = NULL))
      paste(unique(tar_progress()$progress), collapse = ", ")
    },
    error = \(e) "error"
  )
}

switching <- r"---(
library(targets)
store <- tar_repository_cas(
  upload = function(key, path) {
    dir.create(Sys.getenv("FOLDER"), FALSE)
    file.copy(path, file.path(Sys.getenv("FOLDER"), key))
  },
  download = function(key, path) {
    stopifnot(file.copy(file.path(Sys.getenv("FOLDER"), key), path))
  },
  exists = function(key) file.exists(file.path(Sys.getenv("FOLDER"), key))
)
tar_option_set(repository = if (Sys.getenv("STORE") == "cas") store else "local")
list(tar_target(x, 1:3), tar_target(y, sum(x)))
)---"
store_changed <- run_in_new_folder(switching, \() {
  make(STORE = "cas", FOLDER = "one")
  make(STORE = "local", FOLDER = "one")
})
folder_changed <- run_in_new_folder(switching, \() {
  make(STORE = "cas", FOLDER = "one")
  file.rename("one", "two")
  make(STORE = "cas", FOLDER = "two")
})

late <- r"---(
library(targets)
dir.create("cas", FALSE)
dir.create("asked", FALSE)
store <- tar_repository_cas(
  upload = function(key, path) file.copy(path, file.path("cas", key)),
  download = function(key, path) file.copy(file.path("cas", key), path),
  exists = function(key) {
    asked_before <- file.exists(file.path("asked", key))
    file.create(file.path("asked", key))
    asked_before && file.exists(file.path("cas", key))
  },
  list = if (Sys.getenv("LIST") == "yes") {
    function(keys) keys[file.exists(file.path("cas", keys))]
  },
  consistent = FALSE
)
patience <- tar_resources_network(seconds_timeout = 3, seconds_interval = 0.2)
tar_option_set(
  repository = store,
  resources = tar_resources(network = patience)
)
list(tar_target(x, 1))
)---"
without_list <- run_in_new_folder(late, \() make(LIST = "no"))
with_list <- run_in_new_folder(late, \() make(LIST = "yes"))

data.frame(
  check = c(
    "repository changed to local",
    "same store in another folder",
    "late object, store without list function",
    "late object, store with list function"
  ),
  targets_were = c(store_changed, folder_changed, without_list, with_list),
  date = format(Sys.Date()),
  targets_version = as.character(packageVersion("targets"))
) |>
  write.csv("results/store_checks.csv", row.names = FALSE)
