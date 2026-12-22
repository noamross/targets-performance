# Loops where each step needs the result of the step before, so they cannot be vectorized.
# Run from bench/: Rscript run_capped.R vectorize/b8_sequential.R
# Tasks (results/b8_sequential.csv): a running total that never drops below zero (no built-in exists) and
# exponential smoothing (stats::filter() has it). Results within 1e-9 count as the same.
source("_common.R")
OUT <- "vectorize/results/b8_sequential.csv"
set.seed(1); n <- 1e6; x <- rnorm(n)
floor_r <- function(x) { y <- numeric(length(x)); s <- 0; for (i in seq_along(x)) { s <- max(s + x[i], 0); y[i] <- s }; y }
smooth_r <- function(x, a) { y <- numeric(length(x)); s <- x[1]; for (i in seq_along(x)) { s <- a * x[i] + (1 - a) * s; y[i] <- s }; y }
src_floor <- "NumericVector floor_c(NumericVector x) { int n = x.size(); NumericVector y(n); double s = 0; for (int i = 0; i < n; i++) { s = std::max(s + x[i], 0.0); y[i] = s; } return y; }"
src_smooth <- "NumericVector smooth_c(NumericVector x, double a) { int n = x.size(); NumericVector y(n); double s = x[0]; for (int i = 0; i < n; i++) { s = a * x[i] + (1 - a) * s; y[i] = s; } return y; }"
compiled <- requireNamespace("Rcpp", quietly = TRUE) && tryCatch({
  t <- system.time({ Rcpp::cppFunction(src_floor); Rcpp::cppFunction(src_smooth) })[["elapsed"]]
  message(sprintf("compiling two functions took %.1f s", t)); TRUE }, error = function(e) { message("no compiler: ", conditionMessage(e)); FALSE })
note <- if (compiled) sprintf("compiling two functions once took %.1f s", t) else ""
run <- function(task, methods) { message(task); time_methods("vectorize", task, n, methods, OUT, "Rcpp", tolerance = 1e-9, notes = note) }
run("running total that never drops below zero", c(list(
  "for loop" = \() floor_r(x),
  "Reduce(accumulate = TRUE)" = \() Reduce(\(s, v) max(s + v, 0), x, accumulate = TRUE, 0)[-1],
  "vapply() with <<-" = \() { s <- 0; vapply(x, \(v) s <<- max(s + v, 0), 0) }),
  if (compiled) list("Rcpp function" = \() floor_c(x))))
run("exponential smoothing", c(list(
  "for loop" = \() smooth_r(x, 0.1),
  "stats::filter(method = \"recursive\")" = \() as.vector(stats::filter(0.1 * x, 0.9, method = "recursive", init = x[1]))),
  if (compiled) list("Rcpp function" = \() smooth_c(x, 0.1))))
