# Two checks on one computer, without GitHub or a tunnel.
#   1. Can someone who knows only the address join an encrypted pool of workers?
#   2. How soon does the main process notice that a worker was killed?
# Run in gha-parallel/: Rscript experiments/local_checks.R
# Writes results/local_checks.csv. Needs mirai, callr and the openssl program.
library(mirai)

wait_for <- function(condition, seconds = 10) {
  end <- Sys.time() + seconds
  while (!condition() && Sys.time() < end) {
    Sys.sleep(0.01)
  }
  condition()
}
joined <- \() info()[["connections"]] > 0

daemons(url = "tls+tcp://127.0.0.1:0")
url <- nextget("url")
shown <- system2(
  "openssl",
  c("s_client", "-connect", sub(".*//", "", url), "-showcerts"),
  stdout = TRUE,
  stderr = FALSE,
  input = ""
)
certificate <- shown[seq(
  grep("BEGIN CERTIFICATE", shown)[1],
  grep("END CERTIFICATE", shown)[1]
)]
stranger <- callr::r_bg(
  \(url, tlscert) mirai::daemon(url, tlscert = tlscert),
  list(url, c(paste(c(certificate, ""), collapse = "\n"), ""))
)
stranger_joins <- wait_for(joined)
stranger_works <- stranger_joins &&
  identical(mirai("done", .timeout = 5000)[], "done")
stranger$kill()
daemons(0)

daemons(url = "tcp://127.0.0.1:0")
worker <- callr::r_bg(\(url) mirai::daemon(url), list(nextget("url")))
stopifnot(wait_for(joined))
task <- mirai(Sys.sleep(60))
Sys.sleep(1)
killed <- Sys.time()
worker$kill()
stopifnot(wait_for(\() !unresolved(task)), is_error_value(task$data))
noticed <- as.numeric(difftime(Sys.time(), killed, units = "secs"))
daemons(0)

data.frame(
  check = c("stranger_joins", "stranger_gets_tasks", "seconds_to_notice_kill"),
  value = c(stranger_joins, stranger_works, round(noticed, 2)),
  date = format(Sys.Date()),
  mirai = as.character(packageVersion("mirai"))
) |>
  write.csv("results/local_checks.csv", row.names = FALSE)
