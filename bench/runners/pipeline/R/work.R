#' Use a fixed amount of processor time and return a fixed amount of data
#'
#' Prints a `TASK` line with the runner, process and times.
#' @param x Input, so that branches differ.
#' @param units Amount of work; about 0.1 s each on one core.
#' @param megabytes Size of the result.
#' @param name Label for the `TASK` line.
work <- function(x, units, megabytes, name = targets::tar_name()) {
  started <- Sys.time()
  for (unit in seq_len(units)) {
    for (i in 1:80) {
      lm(mpg ~ ., data = mtcars[sample(32, 32, TRUE), ])
    }
    m <- matrix(rnorm(160000), 400)
    solve(crossprod(m) + diag(400))
  }
  cat(sprintf(
    "TASK|%s|%s|%d|%.1f|%.1f\n",
    name,
    Sys.getenv("RUNNER_NAME", Sys.info()[["nodename"]]),
    Sys.getpid(),
    as.numeric(started),
    as.numeric(Sys.time())
  ))
  as.raw(sample.int(256, megabytes * 1e6, replace = TRUE) - 1L)
}
