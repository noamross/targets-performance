# Combine the example runs of all environments: which packages install, load and run where?
#
#   gh run download <run_id> -R noamross/r-cloud-pipelines -p 'runs-*' -D <dir>/<run_id>     # one or more runs
#   Rscript bench/packages/collect.R <dir>
#
# If several runs cover an environment, the newest one counts.
#
# Writes bench/packages/results/examples.csv.gz (one row per example and environment) and bench/packages/results/packages.csv
# (one row per package and environment). An example counts only if it passes in at least one
# environment: the others need a key, a screen or a package that no environment has. It does not count
# against an environment where only a suggested package is missing, or where native R needs more than
# 20 seconds for it.

library(dplyr)
library(purrr)
library(readr)
library(stringr)
library(tidyr)

dir <- commandArgs(trailingOnly = TRUE)[[1]]
files <- tibble(file = Sys.glob(file.path(dir, "*", "runs-*", "runs.txt"))) |>
  separate_wider_regex(
    file,
    c(".*/", run_id = "[0-9]+", "/runs-", way = ".*", "-[0-9]+/runs.txt"),
    cols_remove = FALSE
  ) |>
  filter(file.size(file) > 0) |>
  slice_max(as.numeric(run_id), by = way)
stopifnot(nrow(files) > 0)
chosen <- read_csv("bench/packages/packages.csv", show_col_types = FALSE)
# rig's jobs skip the packages without a portable binary. All other packages leave a "(load)" line.
skipped <- read_csv("bench/packages/results/compiled.csv", show_col_types = FALSE)$package

examples <- files |>
  mutate(line = map(file, read_lines), .keep = "unused") |>
  unnest_longer(line) |>
  filter(str_starts(line, fixed("EX|"))) |>
  separate_wider_delim(
    line,
    "|",
    names = c("ex", "package", "topic", "result", "seconds", "note"),
    too_few = "align_start",
    too_many = "merge"
  ) |>
  mutate(
    seconds = parse_number(seconds),
    note = na_if(str_trim(note), "")
  ) |>
  select(run_id, way, package, topic, result, seconds, note) |>
  distinct(way, package, topic, .keep_all = TRUE) |>
  arrange(way, package, topic)
write_csv(examples, "bench/packages/results/examples.csv.gz", na = "")

loads <- examples |>
  filter(topic == "(load)") |>
  mutate(
    available = result == "ok" |
      !str_detect(coalesce(note, ""), "no binary in the webR repository") &
        !str_detect(
          coalesce(note, ""),
          str_c("^there is no package called \\W", str_escape(package), "\\W$")
        ),
    version = if_else(result == "ok", note, NA),
    load_error = if_else(result == "ok", NA, note)
  ) |>
  select(way, package, available, loads = result, version, load_error)

suggested <- "there is no package called|package must be installed|install is required for"
valid <- examples |>
  filter(topic != "(load)", result == "ok") |>
  distinct(package, topic)
examples_by_package <- expand_grid(way = unique(examples$way), valid) |>
  left_join(
    select(examples, way, package, topic, result, note),
    join_by(way, package, topic)
  ) |>
  mutate(
    result = coalesce(result, "fail"),
    note = coalesce(note, if_else(result == "fail", "no result", NA)),
    not_the_environment = result == "fail" &
      (str_detect(note, suggested) |
        way != "webr" & str_detect(note, "elapsed time limit"))
  ) |>
  filter(!coalesce(not_the_environment, FALSE)) |>
  summarise(
    examples = n(),
    examples_ok = sum(result == "ok"),
    failed = str_flatten(topic[result != "ok"], " "),
    error = note[result != "ok"][1],
    .by = c(way, package)
  )

newest_version <- loads |>
  filter(way == "github") |>
  select(package, tested_version = version)
packages <- distinct(examples, run_id, way) |>
  cross_join(select(chosen, package)) |>
  left_join(loads, join_by(way, package)) |>
  left_join(examples_by_package, join_by(way, package)) |>
  left_join(newest_version, join_by(package)) |>
  mutate(
    available = coalesce(available, FALSE),
    across(c(examples, examples_ok), \(x) coalesce(x, 0L)),
    older = map2_lgl(version, tested_version, \(x, y) {
      !anyNA(c(x, y)) && utils::compareVersion(x, y) < 0
    }),
    tried = !(way %in% c("github", "arm", "slim") & package %in% skipped),
    status = case_when(
      is.na(loads) & tried ~ "no result",
      !available ~ "no binary",
      loads == "fail" ~ "does not load",
      examples == 0 ~ "loads, no examples",
      examples_ok == examples ~ "runs",
      examples_ok == 0 ~ "loads, examples fail",
      .default = "runs in part"
    ),
    error = case_when(
      status == "does not load" ~ load_error,
      status == "no result" ~ "the process crashed",
      status == "no binary" ~ NA,
      .default = error
    )
  ) |>
  select(
    run_id,
    way,
    package,
    status,
    version,
    older,
    examples,
    examples_ok,
    failed,
    error
  )
stopifnot(nrow(packages) == nrow(chosen) * n_distinct(examples$way))
# A job that stopped early looks like many packages without a result.
stopifnot(sum(packages$status == "no result") < 10)
write_csv(packages, "bench/packages/results/packages.csv", na = "")
print(
  packages |>
    count(way, status) |>
    pivot_wider(names_from = status, values_from = n, values_fill = 0)
)
