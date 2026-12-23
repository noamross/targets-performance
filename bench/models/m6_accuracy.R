# What the fast linear solvers give up when two columns are nearly the same.
# Run from bench/: Rscript run_capped.R models/m6_accuracy.R
# results/accuracy.csv: largest error of any coefficient. y is built from known coefficients without noise, so
# any error comes from the solver. `condition` is the condition number of the model matrix (1 = columns
# unrelated); `rcond` is rcond(crossprod(X)), a cheap check that is close to 1 / condition^2.
source("models/_models.R")
OUT <- "models/results/accuracy.csv"
b <- c(1, 2, -1, 0.5, -0.5); n <- 1e4
solvers <- function(X, y) list(
  "lm.fit()" = \() lm.fit(X, y)$coefficients,
  ".lm.fit()" = \() { f <- .lm.fit(X, y); if (f$rank < ncol(X)) NA else f$coefficients },
  "chol() of crossprod(X)" = \() { A <- crossprod(X); chol2inv(chol(A)) %*% crossprod(X, y) },
  "RcppEigen::fastLmPure(method = 0)" = \() RcppEigen::fastLmPure(X, y, 0L)$coefficients,
  "RcppEigen::fastLmPure(method = 2)" = \() RcppEigen::fastLmPure(X, y, 2L)$coefficients,
  "RcppArmadillo::fastLmPure()" = \() RcppArmadillo::fastLmPure(X, y)$coefficients,
  "Rfast::lmfit()" = \() Rfast::lmfit(X, y)$be,
  "collapse::flm(method = \"chol\")" = \() collapse::flm(y, X, method = "chol"),
  "fixest::feols.fit()" = \() fixest::feols.fit(y, X, nthreads = 1, notes = FALSE)$coefficients,
  "glmnet::glmnet(lambda = 0)" = \() { f <- glmnet::glmnet(X[, -1], y, lambda = 0, control = list(thresh = 1e-14), standardize = FALSE); if (f$jerr != 0) stop("did not converge"); c(f$a0, as.vector(f$beta)) })
for (gap in c(1, 1e-3, 1e-6)) {
  set.seed(1); X <- cbind(1, matrix(rnorm(n * 3), n)); X <- cbind(X, X[, 4] + gap * rnorm(n)); y <- drop(X %*% b)
  k <- kappa(X, exact = TRUE); message(sprintf("condition number %.0e", k)); fits <- solvers(X, y)
  for (m in names(fits)) {
    if (grepl("::", m) && !requireNamespace(sub("::.*", "", m), quietly = TRUE)) next
    e <- tryCatch({ v <- as.vector(suppressWarnings(suppressMessages(fits[[m]]()))); if (length(v) != 5 || anyNA(v)) "dropped a column" else max(abs(v - b)) }, error = function(e) if (grepl("did not converge", conditionMessage(e))) "did not converge" else "stopped with an error")
    message(sprintf("  %-38s %s", m, if (is.numeric(e)) sprintf("%.0e", e) else e))
    write_result(cbind(data.frame(topic = "models", task = sprintf("two similar columns, condition number %s", format(signif(k, 1), big.mark = ",", scientific = FALSE)), n = n, method = m, condition = signif(k, 2), rcond = signif(rcond(crossprod(X)), 2),
      max_error = if (is.numeric(e)) e else NA, outcome = if (is.numeric(e)) "fitted" else e, notes = paste("BLAS", BLAS), packages = pkg_versions(Filter(\(p) requireNamespace(p, quietly = TRUE), c("RcppEigen", "RcppArmadillo", "Rfast", "collapse", "fixest", "glmnet")))), bench_env()), OUT)
  }
}
