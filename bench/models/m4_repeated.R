# Many fits that share something: reuse it instead of starting over each time.
# Run from bench/: Rscript run_capped.R models/m4_repeated.R
# Tasks (results/repeated.csv). The value compared is the matrix of coefficients.
source("models/_models.R")
OUT <- "models/results/repeated.csv"
run <- function(task, n, methods) { message(task); time_methods("models", task, n, methods, OUT, c("RcppEigen", "Matrix"), tolerance = TOL, value = \(v) unname(as.vector(v)), notes = paste("BLAS", BLAS)) }

set.seed(1); n <- 2e4; x <- data.frame(x1 = rnorm(n), x2 = rnorm(n), x3 = rnorm(n)); y <- matrix(rnorm(n * 200), ncol = 200)
run("200 outcomes, same predictors, 20,000 rows", n, list(
  "one lm() per outcome" = \() vapply(1:200, \(j) coef(lm(y[, j] ~ x1 + x2 + x3, x)), numeric(4)),
  "one lm() with a matrix of outcomes" = \() coef(lm(y ~ x1 + x2 + x3, x)),
  "one .lm.fit() with a matrix of outcomes" = \() .lm.fit(model.matrix(~ x1 + x2 + x3, x), y)$coefficients))

d <- data.frame(y = rnorm(2000), x[1:2000, ]); idx <- lapply(1:500, \(i) sample(2000, replace = TRUE))
run("500 refits on resampled rows, 2,000 rows", 2000, list(
  "lm(formula, data[i, ])" = \() vapply(idx, \(i) coef(lm(y ~ x1 + x2 + x3, d[i, ])), numeric(4)),
  "model.matrix() once, then .lm.fit(X[i, ], y[i])" = \() { X <- model.matrix(~ x1 + x2 + x3, d); vapply(idx, \(i) .lm.fit(X[i, ], d$y[i])$coefficients, numeric(4)) },
  "row weights and crossprod(X, w * X)" = \() { X <- model.matrix(~ x1 + x2 + x3, d); vapply(idx, \(i) { w <- tabulate(i, 2000); drop(solve(crossprod(X, w * X), crossprod(X, w * d$y))) }, numeric(4)) }))
