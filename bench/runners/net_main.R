# Time mirai tasks through each tunnel. Prints NET|method|metric|value lines.
library(mirai)

rv <- jsonlite::read_json("rendezvous.json")
urls <- c(
  local = "tcp://127.0.0.1:5550",
  cf_ws = paste0("ws://127.0.0.1:5551/", rv$secret),
  cf_tcp = "tcp://127.0.0.1:5552",
  iroh = "tcp://127.0.0.1:5553",
  tailcat = "tcp://127.0.0.1:5554"
)
megabytes <- 20
limit <- 40000 # milliseconds
payload <- readBin("/dev/urandom", "raw", megabytes * 1e6)
row <- \(...) cat("NET", ..., sep = "|", fill = TRUE)
seconds <- \(expr) system.time(expr)[["elapsed"]]

started <- Sys.time()
for (method in names(urls)) {
  daemons(url = urls[[method]], .compute = method)
}
launch_local(1, .compute = "local")

for (method in names(urls)) {
  while (
    info(.compute = method)[["connections"]] < 1 &&
      difftime(Sys.time(), started, units = "secs") < 60
  ) {
    Sys.sleep(0.1)
  }
  if (info(.compute = method)[["connections"]] < 1) {
    row(method, "connected", "no")
    next
  }
  row(
    method,
    "connected_after_s",
    round(as.numeric(difftime(Sys.time(), started, units = "secs")), 1)
  )
  mirai(NULL, .compute = method, .timeout = limit)[]
  rtt <- replicate(
    40,
    seconds(mirai(NULL, .compute = method, .timeout = limit)[])
  )
  row(method, "task_ms_median", round(median(rtt) * 1000, 1))
  row(method, "task_ms_max", round(max(rtt) * 1000, 1))
  everywhere(
    big <<- readBin("/dev/urandom", "raw", n),
    n = megabytes * 1e6,
    .compute = method
  )[]
  for (i in 1:3) {
    up <- seconds(
      sent <- mirai(
        length(x),
        x = payload,
        .compute = method,
        .timeout = limit
      )[]
    )
    down <- seconds(value <- mirai(big, .compute = method, .timeout = limit)[])
    row(
      method,
      "to_worker_mb_s",
      if (is_error_value(sent)) "failed" else round(megabytes / up, 1)
    )
    row(
      method,
      "from_worker_mb_s",
      if (is.raw(value)) round(megabytes / down, 1) else "failed"
    )
  }
}
for (method in names(urls)) {
  daemons(0, .compute = method)
}
