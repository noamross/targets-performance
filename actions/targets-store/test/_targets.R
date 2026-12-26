library(targets)
list(
  tar_target(first, 1 + 1),
  tar_target(file, {
    dir.create("out", showWarnings = FALSE)
    writeLines(format(first), "out/first.txt")
    "out/first.txt"
  }, format = "file"),
  tar_target(second, if (nzchar(Sys.getenv("FAIL"))) stop("on purpose") else as.numeric(readLines(file)) + 1)
)
