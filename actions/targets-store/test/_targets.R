library(targets)
list(
  tar_target(first, 1 + 1),
  tar_target(second, if (nzchar(Sys.getenv("FAIL"))) stop("on purpose") else first + 1)
)
