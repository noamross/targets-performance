# How long from asking GitHub for a runner until R on it is connected?
# Prints LAUNCH|runner|seconds to job start|to R installed|to connected|region lines.
library(mirai)

each <- as.integer(Sys.getenv("EACH", "3"))
runners <- c("ubuntu-slim", "ubuntu-latest", "ubuntu-24.04-arm")
now <- \() as.numeric(Sys.time())
daemons(url = "tcp://127.0.0.1:5555")

github <- function(runner) {
  http_config(
    url = sprintf(
      "https://api.github.com/repos/%s/actions/workflows/bench-runners-worker.yml/dispatches",
      Sys.getenv("GITHUB_REPOSITORY")
    ),
    headers = c(
      Authorization = paste("Bearer", Sys.getenv("GH_TOKEN")),
      Accept = "application/vnd.github+json",
      `User-Agent` = "mirai",
      `Content-Type` = "application/json"
    ),
    data = sprintf(
      '{"ref": "%s", "inputs": {"call": "%%s", "address": "%s", "runner": "%s", "machines": "[%s]", "parent": "%s"}}',
      Sys.getenv("GITHUB_REF_NAME"),
      Sys.getenv("ADDRESS"),
      runner,
      paste(seq_len(each), collapse = ","),
      Sys.getenv("GITHUB_RUN_ID")
    )
  )
}

asked <- now()
for (runner in runners) {
  response <- launch_remote(1, remote = github(runner))
  cat("dispatch", runner, format(response), "\n")
}
connected <- numeric()
while (length(connected) < each * length(runners) && now() - asked < 240) {
  new <- info()[["cumulative"]] - length(connected)
  connected <- c(connected, rep(now() - asked, new))
  Sys.sleep(0.05)
}
cat("CONNECTED", round(connected, 1), sep = "|", fill = 200)

timeline <- everywhere(
  data.frame(
    host = Sys.info()[["nodename"]],
    runner = Sys.getenv("RUNNER_LABEL"),
    job = as.numeric(Sys.getenv("JOB_STARTED")),
    ready = as.numeric(Sys.getenv("WORKER_READY")),
    region = Sys.getenv("WORKER_REGION")
  )
)[]
timeline <- do.call(rbind, timeline)
for (i in seq_len(nrow(timeline))) {
  with(
    timeline[i, ],
    cat(
      "LAUNCH",
      runner,
      round(job - asked, 1),
      round(ready - asked, 1),
      region,
      sep = "|",
      fill = TRUE
    )
  )
}
rtt <- replicate(40, system.time(mirai(NULL)[])[["elapsed"]])
cat("LAUNCH_RTT_MS", round(median(rtt) * 1000, 1), sep = "|", fill = TRUE)
closing <- now()
daemons(0)
cat("CLOSED", round(now() - closing, 1), sep = "|", fill = TRUE)
Sys.sleep(5)
