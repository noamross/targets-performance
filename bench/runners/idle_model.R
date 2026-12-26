# When is it cheaper to keep idle runners than to start new ones?
# A pipeline runs wide, then narrow for a while, then wide again. Extra runners either stop after
# `idle` seconds without tasks, or stay. Bills are whole minutes per job.
# Run in gha-parallel/: Rscript experiments/idle_model.R
# Writes results/idle_model.csv: runner minutes and seconds for each length of the narrow part and
# idle limit. Input: measured start-up times from results/pipeline_*.csv, through report_data.R.
source("report_data.R")

on_demand <- filter(
  arrivals,
  runner_label == "ubuntu-24.04-arm",
  !is.na(asked_at)
)
request_to_job <- median(on_demand$started_at - on_demand$asked_at)
job_to_worker <- median(on_demand$first_task - on_demand$started_at)
wide <- 60 # seconds of work in each wide part once all runners are there

bill <- \(seconds) ceiling(seconds / 60)

scenarios <- expand_grid(
  narrow = seq(10, 600, by = 10),
  idle = c(15, 30, 45, 60, 90, 120, 300, 600),
  phase = seq(0, 55, by = 5) # where in a billed minute the first wide part ends
) |>
  mutate(
    first_wide = wide + phase,
    stays = idle >= narrow,
    delay = if_else(stays, 0, request_to_job + job_to_worker),
    runner_minutes = if_else(
      stays,
      bill(job_to_worker + first_wide + narrow + wide),
      bill(job_to_worker + first_wide + idle) + bill(job_to_worker + wide)
    ),
    seconds = first_wide + narrow + delay + wide
  ) |>
  summarise(
    runner_minutes = mean(runner_minutes),
    seconds = mean(seconds),
    .by = c(narrow, idle)
  )

write.csv(scenarios, "results/idle_model.csv", row.names = FALSE)

# Billed minutes per extra runner above the best limit for the same narrow part.
scenarios |>
  mutate(extra = runner_minutes - min(runner_minutes), .by = narrow) |>
  summarise(worst = max(extra), mean = mean(extra), .by = idle) |>
  mutate(across(c(worst, mean), \(x) round(x, 2))) |>
  print()
print(c(request_to_job = request_to_job, job_to_worker = job_to_worker))
