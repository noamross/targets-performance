# How many R processes should one runner have? Tasks per minute by number of processes.
# Prints CPU|processes|cpus allowed|tasks per minute|BLAS threads per process lines.
library(mirai)

task <- function() {
  for (i in 1:80) {
    lm(mpg ~ ., data = mtcars[sample(32, 32, TRUE), ])
  }
  x <- matrix(rnorm(160000), 400)
  sum(solve(crossprod(x) + diag(400)))
}
cpus <- parallel::detectCores()
measure <- function(processes, tasks = 12 * processes) {
  daemons(processes)
  on.exit(daemons(0))
  everywhere(library(stats))[]
  mirai_map(seq_len(processes), \(i) task(), task = task)[]
  elapsed <- system.time(mirai_map(seq_len(tasks), \(i) task(), task = task)[
    .stop
  ])[["elapsed"]]
  round(tasks / elapsed * 60)
}
allowed <- Sys.getenv("CPUS", cpus)
threads <- Sys.getenv("OMP_NUM_THREADS", "all")
for (processes in unique(c(1, 2, cpus, cpus + 1))) {
  cat(
    "CPU",
    processes,
    allowed,
    measure(processes),
    threads,
    sep = "|",
    fill = TRUE
  )
}
