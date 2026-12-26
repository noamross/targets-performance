# Are runners of one matrix more often in the same region than runners of separate jobs?
# Run from the repository root: Rscript gha-parallel/experiments/placement.R
# Input: gha-parallel/results/runner_placement.csv (written by placement.sh, one row per job)
library(dplyr)

jobs <- read.csv("gha-parallel/results/runner_placement.csv") |>
  as_tibble() |>
  mutate(
    matrix = paste(run_id, sub(" \\(.*", "", job)),
    created = as.POSIXct(created_at, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    started = as.POSIXct(started_at, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  )

pairs <- inner_join(
  jobs,
  jobs,
  by = join_by(label, x$job_id < y$job_id),
  relationship = "many-to-many"
) |>
  mutate(
    minutes_apart = abs(as.numeric(difftime(
      started.x,
      started.y,
      units = "mins"
    ))),
    kind = case_when(
      matrix.x == matrix.y ~ "same matrix",
      run_id.x == run_id.y ~ "same run, separate jobs",
      minutes_apart <= 10 ~ "separate runs, within 10 minutes",
      .default = "separate runs, further apart"
    ),
    same_region = region.x == region.y,
    same_cloud = cloud.x == cloud.y
  )

pairs |>
  summarise(
    pairs = n(),
    same_region_pct = round(100 * mean(same_region), 1),
    same_cloud_pct = round(100 * mean(same_cloud), 1),
    .by = c(label, kind)
  ) |>
  arrange(label, kind) |>
  print(n = 30)

# Jobs that started within seconds of each other, whatever they belong to.
pairs |>
  filter(minutes_apart <= 10) |>
  mutate(seconds_apart = cut(minutes_apart * 60, c(-1, 2, 10, 60, 600))) |>
  summarise(
    pairs = n(),
    same_region_pct = round(100 * mean(same_region), 1),
    .by = c(label, kind, seconds_apart)
  ) |>
  arrange(label, kind, seconds_apart) |>
  print(n = 40)

# What independent draws from the overall region shares would give.
jobs |>
  count(label, region) |>
  summarise(
    jobs = sum(n),
    regions = n(),
    expected_same_region_pct = round(100 * sum((n / sum(n))^2), 1),
    .by = label
  ) |>
  print()

# How many regions one matrix is spread over.
jobs |>
  summarise(
    runners = n(),
    regions = n_distinct(region),
    .by = c(matrix, label)
  ) |>
  filter(runners >= 4) |>
  arrange(desc(runners)) |>
  head(15) |>
  print()
