# Speed and limits of the Actions cache as a store that R writes to directly.
# Prints STORE|what|megabytes|seconds|MB per second lines.
source("gha-parallel/R/tar_repository_actions_cache.R")
store <- actions_cache_methods("probe-")
run <- Sys.getenv("GITHUB_RUN_ID")
row <- \(...) cat("STORE", ..., sep = "|", fill = TRUE)
seconds <- \(expr) system.time(expr)[["elapsed"]]

payload <- jsonlite::fromJSON(rawToChar(jsonlite::base64url_dec(
  strsplit(Sys.getenv("ACTIONS_RUNTIME_TOKEN"), ".", fixed = TRUE)[[1]][2]
)))
row("token_minutes", round((payload$exp - payload$iat) / 60))

for (megabytes in c(0.01, 1, 20, 200)) {
  for (i in seq_len(if (megabytes < 100) 4 else 2)) {
    file <- tempfile()
    copy <- tempfile()
    writeBin(readBin("/dev/urandom", "raw", megabytes * 1e6), file)
    key <- paste(run, megabytes, i, sep = "-")
    up <- seconds(store$upload(key, file))
    look <- seconds(found <- store$exists(key))
    down <- seconds(store$download(key, copy))
    stopifnot(found, tools::md5sum(file) == tools::md5sum(copy))
    row("put", megabytes, round(up, 2), round(megabytes / up, 1))
    row("exists", megabytes, round(look, 2), "")
    row("get", megabytes, round(down, 2), round(megabytes / down, 1))
  }
}

# A runner that dies during an upload leaves a reserved key. Can the same content be stored again?
cut_off <- paste(run, "cut-off", sep = "-")
httr2::request(Sys.getenv("ACTIONS_RESULTS_URL")) |>
  httr2::req_url_path_append(
    "twirp/github.actions.results.api.v1.CacheService/CreateCacheEntry"
  ) |>
  httr2::req_auth_bearer_token(Sys.getenv("ACTIONS_RUNTIME_TOKEN")) |>
  httr2::req_body_json(list(
    key = paste0("probe-", cut_off),
    version = strrep("0", 64)
  )) |>
  httr2::req_perform()
row("cut_off_found_before", "", as.numeric(store$exists(cut_off)), "")
up <- seconds(store$upload(cut_off, file))
row("cut_off_stored_after", "", round(up, 2), "")
store$download(cut_off, copy)
stopifnot(tools::md5sum(file) == tools::md5sum(copy))

# Many small objects at once, from 8 processes: where does the rate limit start?
mirai::daemons(8)
small <- tempfile()
one <- function(i, store, run) {
  file <- tempfile()
  writeLines(paste(run, i, runif(1)), file)
  start <- Sys.time()
  error <- tryCatch(
    {
      store$upload(paste(run, "small", i, sep = "-"), file)
      ""
    },
    error = \(e) conditionMessage(e)
  )
  data.frame(
    at = as.numeric(Sys.time()),
    took = as.numeric(Sys.time() - start),
    error
  )
}
start <- as.numeric(Sys.time())
burst <- mirai::mirai_map(1:320, one, .args = list(store = store, run = run))[]
burst <- do.call(rbind, burst)
row("burst_ok", sum(burst$error == ""), round(max(burst$at) - start, 1), "")
row("burst_failed", sum(burst$error != ""), "", "")
row("burst_seconds_per_object_median", round(median(burst$took), 2), "", "")
row(
  "burst_ok_in_first_minute",
  sum(burst$error == "" & burst$at - start < 60),
  "",
  ""
)
print(table(substr(burst$error, 1, 160)))
