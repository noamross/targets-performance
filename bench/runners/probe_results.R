# Turn the logs of probe runs into tables: results/cpu.csv, network.csv, silence.csv, launch.csv,
# store.csv, keep.csv. Reads the logs from GitHub again each time.
# Run in gha-parallel/: Rscript experiments/probe_results.R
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
logs <- file.path(tempdir(), "logs")
system2("experiments/fetch_logs.sh", c(logs, runs))

first <- \(text, pattern) sub(pattern, "", grep(pattern, text, value = TRUE)[1])
read_log <- function(file) {
  text <- readLines(file, warn = FALSE)
  tibble(
    run_id = basename(dirname(file)),
    job = sub("^[0-9]+-(.*?)-?\\.log$", "\\1", basename(file)),
    cloud = first(text, "^Cloud: "),
    region = first(text, "^(Azure )?Region: "),
    cpu = first(text, "^FACT\\|cpu_model\\|"),
    line = grep("^[A-Z]+[A-Z_]*\\|", text, value = TRUE)
  )
}
lines <- list.files(logs, "log$", recursive = TRUE, full.names = TRUE) |>
  lapply(read_log) |>
  bind_rows()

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
save <- \(x, name) {
  write.csv(x, file.path("results", name), row.names = FALSE, na = "")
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
  save("store.csv")

rows(
  "KEEP",
  c("keep", "shape", "stage", "restore_s", "pipeline_s", "save_s", "folder_mb")
) |>
  select(!c(job, cpu)) |>
  save("keep.csv")
