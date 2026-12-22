# Lasso paths: which package, by the shape of the data?
# Run from bench/: Rscript run_capped.R models/m3_penalized.R [cap_gb] [long] [square] [wide] [sparse]
# (one shape per process in suite.csv: R keeps the memory of earlier shapes)
# Tasks (results/penalized.csv): 100 penalties from the largest useful one down to 1% of it, 20 real effects.
# All packages get the same penalties. The value compared is the fitted values at the 25th, 50th and
# 75th penalty, in units of sd(y); these are iterative solvers, so within 1% of sd(y) counts as the same.
source("models/_models.R")
if (!requireNamespace("glmnet", quietly = TRUE)) { message("glmnet not installed: skipped"); quit(save = "no") }
OUT <- "models/results/penalized.csv"
PKGS <- c("glmnet", "biglasso", "ncvreg", "oem", "adelie", "picasso")
at <- c(25, 50, 75)
run <- function(task, X, y, fits) {
  message(task); f <- glmnet::glmnet(X, y, lambda.min.ratio = 0.01); lam <- f$lambda
  lam <- c(lam, rep(NA, 100))[1:100]; lam <- lam[!is.na(lam)]; i <- pmin(at, length(lam))
  value <- function(v) as.vector(v$a0[i] + t(as.matrix(X %*% v$b[, i]))) / stats::sd(y)
  time_methods("models", task, nrow(X), lapply(fits(X, y, lam), \(g) g), OUT, PKGS, tolerance = 0.01, reps = 3L, value = value,
    notes = sprintf("BLAS %s; %d penalties", BLAS, length(lam)))
}
# Each function returns the intercepts (a0) and a predictors x penalties matrix (b)
split_first <- function(m) list(a0 = as.vector(m[1, ]), b = as.matrix(m[-1, , drop = FALSE]))
fit_dense <- function(X, y, lam) Filter(Negate(is.null), list(
  "glmnet::glmnet()" = \() { f <- glmnet::glmnet(X, y, lambda = lam); list(a0 = f$a0, b = f$beta) },
  "adelie::grpnet()" = \() { f <- adelie::grpnet(X, adelie::glm.gaussian(y), lambda = lam, progress_bar = FALSE, n_threads = 1, early_exit = FALSE); k <- coef(f); list(a0 = k$intercepts, b = Matrix::t(k$betas)) },
  "biglasso::biglasso()" = \() split_first(biglasso::biglasso(bigmemory::as.big.matrix(X), y, lambda = lam, ncores = 1)$beta),
  # oem works on crossprod(X): fast with many more rows than columns, minutes on 5,000 x 5,000
  "oem::oem()" = if (nrow(X) > 10 * ncol(X)) \() split_first(oem::oem(X, y, penalty = "lasso", lambda = lam, ncores = 1)$beta[[1]]),
  "picasso::picasso()" = \() { f <- picasso::picasso(X, y, lambda = lam, family = "gaussian", method = "l1"); list(a0 = as.vector(f$intercept), b = f$beta) },
  "ncvreg::ncvreg(penalty = \"lasso\")" = \() split_first(ncvreg::ncvreg(X, y, penalty = "lasso", lambda = lam)$beta)))
fit_sparse <- function(X, y, lam) Filter(Negate(is.null), list(
  "glmnet::glmnet() on the sparse matrix" = \() { f <- glmnet::glmnet(X, y, lambda = lam); list(a0 = f$a0, b = f$beta) },
  "adelie::grpnet() on the sparse matrix" = \() { f <- adelie::grpnet(adelie::matrix.sparse(X, method = "naive"), adelie::glm.gaussian(y), lambda = lam, progress_bar = FALSE, n_threads = 1, early_exit = FALSE); k <- coef(f); list(a0 = k$intercepts, b = Matrix::t(k$betas)) },
  "oem::oem() on the sparse matrix" = if (nrow(X) >= 10 * ncol(X)) \() split_first(oem::oem(X, y, penalty = "lasso", lambda = lam, ncores = 1)$beta[[1]])))
lasso_set <- function(n, p, filled = NULL) {
  set.seed(1); X <- if (is.null(filled)) matrix(rnorm(n * p), n) else as(rsparsematrix(n, p, filled), "CsparseMatrix")
  list(X = X, y = as.vector(X[, 1:20] %*% rep(c(1, -0.5), 10)) + 2 * rnorm(n))
}
parts <- commandArgs(TRUE); if (!length(parts)) parts <- c("long", "square", "wide", "sparse")
shapes <- list(long = c(1e5, 200), square = c(5e3, 5e3), wide = c(1e3, 2e4)); s_sparse <- c(5e4, 5e3)
if (Sys.getenv("MODELS_SMALL") == "1") { shapes <- list(long = c(2e3, 50), wide = c(300, 1000)); s_sparse <- c(2e3, 300) }
for (s in shapes[intersect(names(shapes), parts)]) {
  if (!fits_or_skip(prod(s) * 8 / 2^20, 8, "lasso")) next
  a <- lasso_set(s[1], s[2]); run(sprintf("lasso path, dense, %s rows x %s columns", fmt_int(s[1]), fmt_int(s[2])), a$X, a$y, fit_dense)
}
if ("sparse" %in% parts) {
  a <- lasso_set(s_sparse[1], s_sparse[2], 0.01)
  run(sprintf("lasso path, 1%% of cells filled, %s rows x %s columns", fmt_int(s_sparse[1]), fmt_int(s_sparse[2])), a$X, a$y, fit_sparse)
}
