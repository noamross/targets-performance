# Turn the logs of probe runs into tables: results/cpu.csv, network.csv, silence.csv, launch.csv,
# and store.csv, keep.csv in ../stores/results/. Reads the saved lines of the logs in ../logs/raw/runners/,
# written by ../logs/save_runs.sh -r.
# Run in bench/runners/: Rscript probe_results.R
library(dplyr)
library(tidyr)

runs <- c(
  "51841296246", # cpu, net
  "51842242617", # cpu, net
  "51842248409", # net
  "51843089433", # net
  "51842907861", # launch
  "51842910817", # store
  "51843677931", # hold
  "51843679993", # loss
  "51848426708", # cpu
  "51848878504", # store
  "51850300031", # keep
  "51852153470", # store, with uploads in parallel blocks
  "51853053879", # keep, with uploads in parallel blocks
  "51853605847", # keep
  "51853605838" # net, with iroh
)
first <- \(text, pattern) sub(pattern, "", grep(pattern, text, value = TRUE)[1])
read_job <- function(text, run_id, job) {
  tibble(
    run_id = run_id,
    job = sub("-$", "", gsub("[^A-Za-z0-9.]+", "-", job)),
    cloud = first(text, "^Cloud: "),
    region = first(text, "^(Azure )?Region: "),
    cpu = first(text, "^FACT\\|cpu_model\\|"),
    line = grep("^[A-Z]+[A-Z_]*\\|", text, value = TRUE)
  )
}
read_run <- function(run_id) {
  text <- readLines(file.path("../logs/raw/runners", paste0(run_id, ".txt")))
  text <- grep(" :: ", text, value = TRUE) # the other lines describe the run and its steps
  job <- sub(" :: .*$", "", text)
  jobs <- split(sub("^.*? :: ", "", text, perl = TRUE), factor(job, unique(job)))
  bind_rows(Map(read_job, jobs, run_id, names(jobs)))
}
lines <- bind_rows(lapply(runs, read_run))

# Rows of one kind, with the fields after the first "|" as columns.
rows <- function(kind, fields) {
  lines |>
    filter(startsWith(line, paste0(kind, "|"))) |>
    separate_wider_delim(
      line,
      "|",
      names = c(NA, fields),
      too_few = "align_start"
    ) |>
    mutate(across(all_of(fields), \(x) type.convert(x, as.is = TRUE)))
}
save <- \(x, name, folder = "results") {
  write.csv(x, file.path(folder, name), row.names = FALSE, na = "")
}

# setup.sh prints a CPU line of its own in every job, with only the processor's name.
rows("CPU", c("processes", "cpus_allowed", "tasks_per_minute", "threads")) |>
  filter(!is.na(tasks_per_minute)) |>
  mutate(
    label = sub("^cpu-", "", job),
    threads = coalesce(as.character(threads), "1"),
    .before = cloud
  ) |>
  select(!job) |>
  save("cpu.csv")

ends <- lines |>
  filter(grepl("^net-(main|worker)-[a-h]-", job)) |>
  distinct(run_id, job, cloud, region) |>
  extract(
    job,
    c("side", "pair"),
    "net-(main|worker)-([a-h])-",
    remove = FALSE
  ) |>
  mutate(label = sub(".*-[a-h]-", "", job)) |>
  select(run_id, side, pair, cloud, region, label) |>
  pivot_wider(names_from = side, values_from = c(cloud, region, label)) |>
  extract(
    label_main,
    c("main", "worker"),
    "^(ubuntu-(?:slim|latest|24\\.04-arm))-(ubuntu-(?:slim|latest|24\\.04-arm))$"
  ) |>
  select(!label_worker)
rows("NET", c("method", "metric", "value")) |>
  extract(job, c("side", "pair"), "net-(main|worker)-([a-h])-") |>
  filter(side == "main" | metric == "reachable") |>
  # Runs up to 51853605838 log an upload that hit the limit (20 MB in 40 s) as this speed.
  mutate(
    value = if_else(
      metric == "to_worker_mb_s" & value == "0.5",
      "failed",
      as.character(value)
    )
  ) |>
  select(run_id, pair, method, metric, value) |>
  left_join(ends, by = c("run_id", "pair")) |>
  save("network.csv")

bind_rows(
  hold = rows("HOLD", c("method", "outcome", "seconds")),
  loss = rows("LOSS", c("method", "outcome", "seconds")),
  .id = "probe"
) |>
  select(!cpu) |>
  save("silence.csv")

rows("LAUNCH", c("label", "job_started_s", "r_ready_s", "worker_region")) |>
  select(run_id, label, job_started_s, r_ready_s, worker_region) |>
  save("launch.csv")

rows("STORE", c("what", "megabytes", "seconds", "mb_per_s")) |>
  select(run_id, cloud, region, what, megabytes, seconds, mb_per_s) |>
  save("store.csv", "../stores/results")

rows(
  "KEEP",
  c("keep", "shape", "stage", "restore_s", "pipeline_s", "save_s", "folder_mb")
) |>
  select(!c(job, cpu)) |>
  save("keep.csv", "../stores/results")
