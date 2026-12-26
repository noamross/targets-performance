# Turn the result lines of the benchmark runs into one table per kind of measurement.
#
#   Rscript bench/logs/collect.R
#
# Input: bench/logs/raw/<run_id>.txt, written by bench/logs/save_runs.sh. Each line is
# "<job> :: KIND|field|..." or "<job> :: KIND,field,...". A run's first line gives its commit and time.
# Output: bench/<topic>/results/<kind>.csv, with the topics below. Every row keeps its run_id, which bench/logs/results/runs.csv explains.
# Also bench/install/results/set_sizes.csv, from the lock files in bench/install/sets.

library(dplyr)
library(purrr)
library(readr)
library(stringr)
library(tidyr)

raw_dir <- "bench/logs/raw"
topics <- list(
  logs = c("runs", "job_times"),
  install = c("installs", "prebuilt", "set_sizes"),
  environments = c("environments", "capabilities", "freebsd", "machines", "workflows"),
  packages = "compiled",
  containers = c("containers", "container_dev", "pulls"),
  wasm = c("js_runtimes", "workers", "worker_loader")
)
topic_of <- set_names(rep(names(topics), lengths(topics)), unlist(topics))

files <- list.files(raw_dir, pattern = "^[0-9]+\\.txt$", full.names = TRUE)
stopifnot(length(files) > 0)

lines <- files |>
  set_names(str_extract(basename(files), "[0-9]+")) |>
  map(\(file) tibble(line = read_lines(file))) |>
  list_rbind(names_to = "run_id") |>
  separate_wider_regex(
    line,
    c(job = "(?:.*? :: )?", kind = "[A-Z]+", sep = "[|,]", rest = ".*"),
    too_few = "align_start",
    cols_remove = FALSE
  ) |>
  mutate(job = str_remove(job, " :: $"))

# Split the lines of one kind into columns. The last column takes what is left.
fields <- function(of_kind, names) {
  found <- filter(lines, kind == of_kind)
  parts <- map2(found$rest, found$sep, \(rest, by) {
    str_split_fixed(rest, fixed(by), n = length(names))[1, ]
  })
  columns <- set_names(seq_along(names), names) |>
    map(\(i) na_if(str_trim(map_chr(parts, i)), ""))
  bind_cols(select(found, run_id, job), as_tibble(columns))
}
number <- function(x) suppressWarnings(as.numeric(x)) # "failed" and "" become NA
save <- function(data, name) {
  write_csv(data, file.path("bench", topic_of[[name]], "results", paste0(name, ".csv")), na = "")
  cat(sprintf("%-14s %5d rows\n", name, nrow(data)))
}

# Runs ----
runs <- fields("RUN", c("id", "commit", "started", "conclusion")) |>
  select(run_id, commit, started, conclusion)
save(runs, "runs")

# Jobs: how long each took, from start to end ----
job_times <- lines |>
  filter(kind == "TIME") |>
  separate_wider_delim(
    rest,
    "|",
    names = c("name", "conclusion", "start", "end")
  ) |>
  mutate(
    seconds = as.numeric(difftime(
      lubridate::ymd_hms(end),
      lubridate::ymd_hms(start),
      units = "secs"
    ))
  ) |>
  select(run_id, job = name, conclusion, seconds)
save(job_times, "job_times")

# Environments: one JSON object per check ----
environments <- lines |>
  filter(kind == "ENV", str_starts(rest, fixed("{"))) |>
  mutate(parsed = map(rest, \(x) jsonlite::fromJSON(x))) |>
  mutate(
    variant = str_extract(job, "^[^/]+(?= / )") |> coalesce("check"),
    environment = map_chr(parsed, "environment"),
    label = map_chr(parsed, "label"),
    status = map_chr(parsed, "status"),
    across(
      parsed,
      list(
        setup_s = \(p) map_dbl(p, \(x) x$setup_s %||% NA),
        run_s = \(p) map_dbl(p, \(x) x$run_s %||% NA),
        peak_mib = \(p) map_dbl(p, \(x) x$peak_mib %||% NA),
        disk_mb = \(p) map_dbl(p, \(x) x$disk_mb %||% NA),
        denied = \(p) map_chr(p, \(x) str_flatten(x$denied, " ")),
        note = \(p) map_chr(p, \(x) x$note %||% "")
      ),
      .names = "{.fn}"
    )
  ) |>
  select(
    run_id,
    variant,
    environment,
    label,
    status,
    setup_s,
    run_s,
    peak_mib,
    disk_mb,
    denied,
    note
  )
save(environments, "environments")

# Capability probes. The job names the environment ----
capabilities <- fields("CAP", c("probe", "result", "seconds", "detail")) |>
  separate_wider_regex(
    job,
    c(variant = "[^/]*", " / ", label = ".*"),
    too_few = "align_start"
  ) |>
  mutate(
    label = str_remove(coalesce(label, variant), " \\(required\\)$"),
    source = case_when(
      str_detect(label, "webR") ~ "webr",
      str_detect(variant, "pixi") ~ "conda-forge",
      .default = "rig"
    ),
    seconds = number(seconds)
  ) |>
  select(run_id, source, label, probe, result, seconds, detail)
save(capabilities, "capabilities")

# Installs into a bare machine or image: seconds for tools, R and packages ----
install_columns <- c(
  "recipe",
  "set",
  "arch",
  "tools_s",
  "r_s",
  "packages_s",
  "download_mb",
  "disk_mb",
  "smoke",
  "image"
)
# bench/install/on_the_fly.sh ends its lines, for installs inside an image, with the time.
in_images <- lines |>
  filter(str_detect(line, "T[0-9]{2}:[0-9]{2}$")) |>
  mutate(rest = str_remove(line, ".* :: ")) |>
  separate_wider_delim(
    rest,
    ",",
    names = c(install_columns, "cpus", "memory", "time")
  )
installs <- fields("ROW", install_columns) |>
  bind_rows(in_images) |>
  filter(recipe != "webr_node") |>
  mutate(
    # In the two runs named here, GitHub gave the limit to the job without one.
    two_cpus = str_ends(job, ", 2\\)") |
      coalesce(cpus == "2", FALSE) |
      run_id %in%
        c("51850132988", "51850834860") &
        str_detect(job, "ubuntu-latest, pipeline, rig"),
    where = str_extract(job, "ubuntu-[a-z0-9.-]+") |>
      coalesce(str_extract(image, "^[^,]+"), "ubuntu-latest") |>
      str_c(if_else(two_cpus, ", 2 CPUs", "")),
    result = str_extract(smoke, "^[^;]+"),
    load_s = number(str_extract(smoke, "(?<=load_s=)[0-9.]+")),
    peak_mb = number(str_extract(smoke, "(?<=peak_mb=)[0-9.]+")),
    r_version = str_extract(smoke, "(?<=R=)[0-9.]+"),
    across(c(tools_s, r_s, packages_s, download_mb, disk_mb), number)
  ) |>
  select(
    run_id,
    where,
    recipe,
    set,
    arch,
    tools_s,
    r_s,
    packages_s,
    download_mb,
    disk_mb,
    load_s,
    peak_mb,
    r_version,
    result
  )
save(installs, "installs")

# FreeBSD ----
freebsd <- fields("RESULT", c("test", "result")) |> select(-job)
save(freebsd, "freebsd")

# Prebuilding: install, cache, archive, image ----
prebuilt <- fields(
  "PRE",
  c("set", "way", "seconds", "transfer_mb", "disk_mb")
) |>
  mutate(across(c(seconds, transfer_mb, disk_mb), number)) |>
  select(run_id, set, way, seconds, transfer_mb, disk_mb)
steps <- lines |>
  filter(kind == "STEP") |>
  separate_wider_delim(
    rest,
    "|",
    names = c("step_job", "step", "start", "end"),
    too_many = "merge"
  ) |>
  mutate(
    seconds = as.numeric(difftime(
      lubridate::ymd_hms(end),
      lubridate::ymd_hms(start),
      units = "secs"
    ))
  ) |>
  select(run_id, job = step_job, step, seconds)
cache <- steps |>
  filter(str_detect(step, "cache"), str_starts(job, "cache-")) |>
  mutate(
    set = str_extract(job, "(?<=\\()[^)]+"),
    way = str_replace(str_extract(job, "^cache-[a-z]+"), "-", "_")
  ) |>
  select(run_id, set, way, seconds)
save(bind_rows(prebuilt, cache), "prebuilt")

pulls <- fields("PULL", c("image", "seconds", "compressed_mb", "unused")) |>
  mutate(
    across(c(seconds, compressed_mb), number),
    way = "docker pull"
  ) |>
  select(run_id, image, way, seconds, compressed_mb)
job_container <- steps |>
  filter(step == "Initialize containers") |>
  mutate(
    image = str_extract(job, "(?<=\\()[^)]+"),
    way = "container: in a workflow"
  ) |>
  select(run_id, image, way, seconds)
save(bind_rows(pulls, job_container), "pulls")

# WebAssembly ----
workers <- fields(
  "WEBR",
  c(
    "set",
    "packages",
    "bundle_mib",
    "cold_s",
    "first_call_s",
    "warm_s",
    "r_memory_mib",
    "js_memory_mib",
    "result"
  )
) |>
  mutate(across(packages:js_memory_mib, number)) |>
  select(-job)
save(workers, "workers")

loader <- fields("LOADER", c("set", "first_s", "warm_s", "result")) |>
  mutate(across(c(first_s, warm_s), number)) |>
  select(-job)
save(loader, "worker_loader")

js_runtimes <- fields(
  "EDGE",
  c(
    "runtime",
    "version",
    "way",
    "set",
    "start_s",
    "first_call_s",
    "warm_ms",
    "rss_mb",
    "result",
    "memory",
    "name"
  )
) |>
  mutate(across(c(start_s, first_call_s, warm_ms, rss_mb), number)) |>
  select(-job)
# lambda.sh prints a line per request instead: start R, load and call dplyr, call again.
# Its fields are seconds, milliseconds inside the function, memory, answer, and the limit.
lambda <- js_runtimes |>
  filter(runtime == "lambda") |>
  select(
    run_id:way,
    s = start_s,
    ms = first_call_s,
    mb = warm_ms,
    memory = result
  ) |>
  summarise(
    set = "dplyr",
    start_s = s[1],
    first_call_s = s[2],
    warm_ms = ms[3],
    rss_mb = max(mb),
    result = "ok",
    name = "lambda",
    .by = c(run_id, runtime, version, way, memory)
  )
js_runtimes <- js_runtimes |> filter(runtime != "lambda") |> bind_rows(lambda)
save(js_runtimes, "js_runtimes")

# Web apps in containers of Cloudflare's sizes ----
containers <- fields(
  "SIZE",
  c(
    "app",
    "instance",
    "vcpu",
    "memory_mib",
    "workers",
    "start_s",
    "four_tasks_s",
    "latency_ms",
    "peak_mib",
    "result"
  )
) |>
  mutate(across(vcpu:peak_mib, number), result = str_remove(result, ";$")) |>
  select(-job)
save(containers, "containers")

# The same image in wrangler dev: apps, and a targets job that keeps its store in R2 ----
dev <- fields(
  "DEV",
  c("app", "start_s", "four_tasks_s", "latency_ms", "result")
) |>
  mutate(across(start_s:latency_ms, number), what = "app") |>
  select(run_id, what, name = app, seconds = start_s, four_tasks_s, result)
jobs <- fields("JOB", c("round", "rest")) |>
  mutate(
    what = "targets job",
    seconds = number(str_extract(rest, "[0-9.]+$")),
    result = str_extract(rest, '(?<="output":")[^\\\\"]+') |> str_trim()
  ) |>
  select(run_id, what, name = round, seconds, result)
save(bind_rows(dev, jobs), "container_dev")

# Whole workflows ----
workflows <- fields(
  "WF",
  c("renderer", "workers", "result", "seconds", "detail")
) |>
  mutate(
    where = str_extract(job, "(?<=\\()[^)]+"),
    across(c(workers, seconds), number)
  ) |>
  select(run_id, where, renderer, workers, result, seconds, detail)
save(workflows, "workflows")

# Packages compiled because no portable binary exists ----
compiled <- fields(
  "SRC",
  c("package", "seconds", "result", "system_packages", "error")
) |>
  mutate(across(c(seconds, system_packages), number)) |>
  select(-job)
save(compiled, "compiled")

# Facts about the machines ----
machines <- fields("FACT", c("fact", "value")) |>
  distinct(run_id, job, fact, value)
save(machines, "machines")

# Package sets: how many packages each lock file installs ----
set_sizes <- read_csv("bench/install/sets/sets.csv", show_col_types = FALSE) |>
  mutate(
    lock = file.path("bench/install/sets", set, "rproj.lock"),
    packages = map_int(lock, \(file) {
      lock <- read_lines(file)
      sum(lock == "[[targets.packages]]") / sum(lock == "[[targets]]")
    })
  ) |>
  select(set, label, description, packages)
save(set_sizes, "set_sizes")
