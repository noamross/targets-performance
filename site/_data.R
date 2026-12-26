# Readers and formatters that all pages share. Numbers come from bench/<topic>/results/ (measured;
# docs/architecture.md says by what) and data/sources/ (published, with URLs).
library(dplyr)
library(ggplot2)
library(purrr)
library(readr)
library(stringr)
library(tidyr)

root <- if (dir.exists("bench")) "." else ".."
repo_url <- "https://github.com/noamross/r-cloud-pipelines"
# A results file by its name, in whichever of the topics about cloud machines it is
topics <- c("containers", "environments", "install", "logs", "packages", "wasm")
result_path <- function(file) {
  path <- file.path("bench", topics, "results", file) |>
    keep(\(path) file.exists(file.path(root, path)))
  stopifnot(length(path) == 1)
  path
}
result <- function(name) {
  file.path(root, result_path(paste0(name, ".csv"))) |>
    read_csv(show_col_types = FALSE, guess_max = Inf) |>
    mutate(across(any_of("run_id"), as.character))
}
runs <- result("runs")

# Keep the rows from the newest run in which each combination of `by` was measured.
newest <- function(data, by) {
  data |>
    left_join(select(runs, run_id, started), join_by(run_id)) |>
    filter(started == max(started), .by = all_of(by)) |>
    select(-started)
}
# The single value of `column` in the rows that match. Stops if there is not exactly one.
value <- function(data, column, ...) {
  found <- filter(data, ...)[[column]]
  stopifnot(length(found) == 1)
  found
}

# Formats ----
seconds <- function(x) {
  case_when(
    is.na(x) ~ "",
    x < 0.0995 ~ sprintf("%.0f ms", x * 1000),
    x < 9.95 ~ sprintf("%.1f s", x),
    x < 120 ~ sprintf("%.0f s", x),
    .default = sprintf("%.0f min", x / 60)
  )
}
megabytes <- function(x) {
  case_when(
    is.na(x) ~ "",
    x >= 1000 ~ sprintf("%.1f GB", x / 1000),
    .default = sprintf("%.0f MB", x)
  )
}
percent <- function(x) sprintf("%.0f%%", 100 * x)
between <- function(x, format = seconds) {
  ends <- unique(format(range(x, na.rm = TRUE)))
  if (length(ends) == 1) {
    return(ends)
  }
  # "3.2 to 3.5 s": name the unit once if it is the same
  units <- str_extract(ends, "[A-Za-z]+$")
  if (isTRUE(units[[1]] == units[[2]])) {
    ends[[1]] <- str_remove(ends[[1]], " [A-Za-z]+$")
  }
  str_flatten(ends, " to ")
}
table_md <- function(data, caption, align = NULL) {
  knitr::kable(
    data,
    format = "pipe",
    caption = caption,
    align = align,
    row.names = FALSE
  )
}

# Sources ----
# For captions: the saved lines of the runs that `data` comes from, linked, and the table with the numbers
run_source <- function(data, file) {
  used <- filter(runs, run_id %in% data$run_id)
  stopifnot(nrow(used) > 0)
  links <- sprintf(
    "[%s](%s/blob/main/bench/logs/raw/%s.txt)",
    used$run_id,
    repo_url,
    used$run_id
  )
  sprintf(
    "Source: GitHub Actions %s %s, %s; [`%s`](%s/blob/main/%s).",
    if (nrow(used) == 1) "run" else "runs",
    str_flatten_comma(links),
    str_flatten(
      unique(format(range(as.Date(used$started)), "%Y-%m-%d")),
      " to "
    ),
    file,
    repo_url,
    result_path(file)
  )
}
published_values <- read_csv(
  file.path(root, "data/sources/values_cloud.csv"),
  show_col_types = FALSE
)
published_facts <- read_csv(
  file.path(root, "data/sources/facts_cloud.csv"),
  show_col_types = FALSE
)
retrieved <- published_values$retrieved |>
  range() |>
  format("%Y-%m-%d") |>
  unique() |>
  str_flatten(" to ")
# 1800 seconds -> 30 min, 10240 MB -> 10 GB
readable <- function(value, unit) {
  x <- suppressWarnings(as.numeric(value))
  case_when(
    unit %in% c("s", "seconds") & x >= 120 ~ sprintf("%g min", x / 60),
    unit == "MB" & x >= 1024 ~ sprintf("%g GB", x / 1024),
    .default = str_trim(paste(value, coalesce(unit, "")))
  )
}
# A published value with its unit, as a link to the page it was read from
published <- function(key, text = NULL) {
  row <- filter(published_values, .data$key == .env$key)
  stopifnot(nrow(row) == 1)
  text <- text %||% readable(row$value, row$unit)
  sprintf("[%s](%s)", text, row$source_url)
}
# The page that a claim or a value was read from
source_url <- function(key) {
  url <- bind_rows(published_facts, published_values) |>
    filter(.data$key == .env$key) |>
    pull(source_url)
  stopifnot(length(url) == 1)
  url
}

# Show a file of the repository in a code block. Use in a chunk with `output: asis`.
show_file <- function(path, language, lines = TRUE) {
  text <- read_lines(file.path(root, path))[lines]
  cat(
    sprintf("```{.%s filename=\"%s\"}", language, path),
    text,
    "```",
    "",
    sep = "\n"
  )
}

# Charts ----
ink <- c(primary = "#191919", secondary = "#5f6368", grid = "#e4e4e4")
series <- c("#257de0", "#f47230", "#00b894")
theme_set(
  theme_minimal(base_size = 12) +
    theme(
      text = element_text(colour = ink[["primary"]]),
      axis.text = element_text(colour = ink[["primary"]]),
      axis.title = element_text(colour = ink[["secondary"]]),
      panel.grid.major = element_line(colour = ink[["grid"]], linewidth = 0.3),
      panel.grid.minor = element_blank(),
      legend.position = "top",
      legend.justification = "left",
      legend.title = element_blank()
    )
)
knitr::opts_chunk$set(dev = "svglite", fig.align = "left")

# Data that several pages use ----
set_sizes <- result("set_sizes")
size_of <- function(set) value(set_sizes, "packages", .data$set == .env$set)
checks <- result("environments") |> newest(c("variant", "environment"))
# These ran in containers on a GitHub runner, with the platform's limits: see methods.qmd
imitated <- \(environment) str_detect(environment, "^(claude|copilot|cloudflare|lambda|cloud-run|supabase)")
# Web apps by container size. The first round of slow requests also waits for the workers to load
# their packages. Later versions of the test leave it out, so only the first run has it.
app_runs <- result("containers") |> filter(str_starts(result, "ok"))
first_round <- filter(app_runs, run_id == "51832565574")
apps <- app_runs |>
  summarise(
    start_s = median(start_s), runs = n(),
    across(c(four_tasks_s, latency_ms, peak_mib), \(x) median(x[run_id != "51832565574"])),
    .by = c(app, instance, vcpu, memory_mib, workers)
  )
prebuilt <- result("prebuilt") |>
  filter(seconds > 0 | !is.na(transfer_mb)) |>
  newest(c("set", "way"))
pulls <- result("pulls") |> newest(c("image", "way"))
# The recipes changed after the first run, so only later runs compare them fairly.
# Installs inside a public image
in_images <- result("installs") |>
  filter(str_detect(where, "/")) |>
  newest("recipe")
in_public <- function(recipe, column = "packages_s") {
  value(in_images, column, .data$recipe == .env$recipe)
}
installs <- result("installs") |>
  semi_join(
    filter(runs, started > as.POSIXct("2026-12-25 18:55", tz = "UTC")),
    join_by(run_id)
  )
recipe_names <- c(
  rig = "rig",
  pixi = "pixi, conda-forge",
  rv = "rv",
  snapshot = "install.packages() in rig's R",
  standalone = "install.packages() in Posit's standalone R",
  pak = "pak",
  renv = "renv::restore()",
  `r-lib-actions-empty` = "r-lib/actions, first run",
  `r-lib-actions-full` = "r-lib/actions, later runs (cache)"
)
tools <- installs |>
  filter(set == "pipeline", where == "ubuntu-latest") |>
  mutate(
    label = recipe_names[recipe],
    total_s = tools_s + r_s + packages_s
  )
stopifnot(!anyNA(tools$label))
# What bench/install/recipes/_run.sh found out about each install: links, caches, time to flush
install_facts <- result("machines") |>
  separate_wider_regex(
    job,
    c(
      "bare \\(",
      runner = "[^,]+",
      ", ",
      set = "[^,]+",
      ", ",
      recipe = "[^,)]+",
      cpus = ".*"
    ),
    too_few = "align_start"
  ) |>
  filter(
    set == "pipeline",
    cpus != ", 2)",
    fact %in%
      c("cache_before_mb", "flush_s", "hard_linked_files", "library_files")
  ) |>
  mutate(value = parse_number(value)) |>
  pivot_wider(names_from = fact, values_from = value)
stopifnot(nrow(install_facts) > 0, install_facts$cache_before_mb <= 1)
