# Does a tunnel survive a long silent task, and when does the main side notice a lost runner?
# MODE=hold: one task of 10 minutes per method, no other traffic.
# MODE=loss: the worker cuts its network 30 seconds after connecting; time until the task fails.
# Prints HOLD|method|outcome|seconds or LOSS|method|outcome|seconds lines.
library(mirai)

mode <- toupper(Sys.getenv("MODE"))
rv <- jsonlite::read_json("rendezvous.json")
urls <- c(
  cf_ws = paste0("ws://127.0.0.1:5551/", rv$secret),
  cf_tcp = "tcp://127.0.0.1:5552",
  iroh = "tcp://127.0.0.1:5553",
  tailcat = "tcp://127.0.0.1:5554"
)
for (method in names(urls)) {
  daemons(url = urls[[method]], .compute = method)
}
connected <- \(method) info(.compute = method)[["connections"]] > 0
started <- proc.time()[["elapsed"]]
elapsed <- \() proc.time()[["elapsed"]] - started
while (!all(vapply(names(urls), connected, TRUE)) && elapsed() < 60) {
  Sys.sleep(0.2)
}
methods <- Filter(connected, names(urls))
for (method in setdiff(names(urls), methods)) {
  cat(mode, method, "never connected", "", sep = "|", fill = TRUE)
}

started <- proc.time()[["elapsed"]]
tasks <- lapply(methods, \(method) {
  mirai(
    {
      Sys.sleep(600)
      "finished"
    },
    .compute = method
  )
})
names(tasks) <- methods
while (length(tasks) && elapsed() < 630) {
  for (method in names(tasks)) {
    if (!unresolved(tasks[[method]])) {
      value <- tasks[[method]]$data
      outcome <- if (is_error_value(value)) {
        paste("error", format(unclass(value)))
      } else {
        value
      }
      cat(mode, method, outcome, round(elapsed()), sep = "|", fill = TRUE)
      tasks[[method]] <- NULL
    }
  }
  Sys.sleep(0.5)
}
for (method in names(tasks)) {
  cat(mode, method, "still waiting", round(elapsed()), sep = "|", fill = TRUE)
}
