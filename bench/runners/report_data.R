# Tables and small functions for findings.qmd. Reads ../*/results/ and data/sources/, writes nothing.
library(dplyr)
library(tidyr)
library(ggplot2)

results <- function(name) {
  file <- Sys.glob(file.path("../*/results", name))
  stopifnot(length(file) == 1)
  read.csv(file, na.strings = c("", "NA")) |>
    mutate(across(any_of(c("pipeline", "run_id", "job_id")), as.character))
}
seconds <- \(x) as.numeric(as.POSIXct(x, "UTC", "%Y-%m-%dT%H:%M:%SZ"))

# Sources: value("key") is a number from the web, link("key", "text") points to where it is from.
sources <- list.files("../../data/sources", "_(cloud|runners)\\.csv$", full.names = TRUE) |>
  lapply(read.csv, colClasses = "character") |>
  bind_rows()
source_row <- function(name) {
  row <- filter(sources, key == name)
  stopifnot("no such source" = nrow(row) == 1)
  row
}
value <- \(name) as.numeric(source_row(name)$value)
link <- \(name, text) sprintf("[%s](%s)", text, source_row(name)$source_url)

minutes <- function(x) sprintf("%d:%02d", round(x) %/% 60L, round(x) %% 60L)
span <- function(x, digits = 0) {
  ends <- unique(format(round(range(x), digits), nsmall = digits, trim = TRUE))
  paste(ends, collapse = "–")
}
percent <- \(x) paste0(round(100 * x), "%")

# One row per pipeline run: how long it took and what it cost.
jobs <- results("pipeline_jobs.csv") |>
  mutate(across(c(created_at, started_at, completed_at), seconds))
tasks <- results("pipeline_tasks.csv") |>
  filter(kind == "task") |>
  mutate(
    across(c(start, end), as.numeric),
    group = sub("_[0-9a-f]+$", "", name)
  )
launches <- results("pipeline_tasks.csv") |>
  filter(kind == "launch") |>
  mutate(
    pipeline,
    asked_at = as.numeric(start),
    runners = as.integer(sub(".*runners ", "", name)),
    .keep = "none"
  )
mains <- jobs |>
  filter(job == "main") |>
  select(pipeline, zero = started_at, main = runner)
runs <- results("pipeline_runs.csv") |>
  left_join(
    jobs |>
      mutate(busy_for = completed_at - started_at) |>
      summarise(
        jobs = n(),
        runner_minutes = sum(busy_for) / 60,
        billed_minutes = sum(ceiling(busy_for / 60)),
        paid_seconds = sum(
          busy_for * if_else(runner_label == "ubuntu-slim", 1, 4)
        ),
        .by = pipeline
      ),
    by = "pipeline"
  ) |>
  left_join(
    tasks |>
      summarise(tasks = n(), task_seconds = sum(end - start), .by = pipeline),
    by = "pipeline"
  ) |>
  mutate(took = end - start, used = task_seconds / paid_seconds)
run <- function(name) {
  row <- filter(runs, label == name)
  stopifnot("no such run" = nrow(row) == 1)
  row
}

# Seconds from asking for more runners until the first task on each of them.
arrivals <- tasks |>
  left_join(mains, by = "pipeline") |>
  filter(runner != main) |>
  summarise(first_task = min(start), .by = c(pipeline, runner)) |>
  left_join(
    select(jobs, pipeline, runner, runner_label, created_at, started_at),
    by = c("pipeline", "runner")
  ) |>
  left_join(
    filter(launches, runners > 0),
    join_by(pipeline, closest(started_at >= asked_at))
  ) |>
  select(
    pipeline,
    runner,
    runner_label,
    asked_at,
    created_at,
    started_at,
    first_task
  )
