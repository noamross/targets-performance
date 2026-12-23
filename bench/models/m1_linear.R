# Which function fits a linear model fastest, by the size and shape of the data?
# Run from bench/: Rscript run_capped.R models/m1_linear.R
# Tasks (results/linear.csv): dense data (long, medium, nearly square, many small fits), factors with
# many levels, and sparse data. The value compared is the vector of coefficients.
source("models/_models.R")
OUT <- "models/results/linear.csv"
PKGS <- c("Matrix", "RcppEigen", "RcppArmadillo", "Rfast", "collapse", "fixest", "glmnet")
run <- function(task, n, methods, ...) { message(task); time_methods("models", task, n, methods, OUT, PKGS, tolerance = TOL, value = \(v) unname(as.vector(v)), notes = paste("BLAS", BLAS), ...) }

# Dense: the model matrix X exists, so only the solver is compared (lm() also builds its model frame)
dense <- function(X, y) list(
  "lm()" = \() coef(lm(y ~ X - 1)),
  "lm.fit()" = \() lm.fit(X, y)$coefficients,
  ".lm.fit()" = \() .lm.fit(X, y)$coefficients,
  "chol() of crossprod(X)" = \() { A <- crossprod(X); chol2inv(chol(A)) %*% crossprod(X, y) },
  "RcppEigen::fastLmPure(method = 2)" = \() RcppEigen::fastLmPure(X, y, 2L)$coefficients,
  "RcppArmadillo::fastLmPure()" = \() RcppArmadillo::fastLmPure(X, y)$coefficients,
  "Rfast::lmfit()" = \() Rfast::lmfit(X, y)$be,
  "collapse::flm(method = \"chol\")" = \() collapse::flm(y, X, method = "chol"),
  "fixest::feols.fit()" = \() fixest::feols.fit(y, X, nthreads = 1)$coefficients)
for (s in list(c(1e6, 10), c(3e4, 200), c(2000, 800))) {
  if (!fits_or_skip(prod(s) * 8 / 2^20, 8, "dense")) next
  a <- dense_set(s[1], s[2]); run(sprintf("dense, %s rows x %s columns", fmt_int(s[1]), s[2]), s[1], dense(a$X, a$y))
}
a <- dense_set(100, 5)
run("2,000 separate fits of 100 rows x 5 columns", 100, lapply(dense(a$X, a$y), \(f) \() { for (i in 1:2000) v <- f(); v }))

# Factors with many levels: only the slopes of x1 and x2 are compared
factor_set <- function(n, levels) {
  set.seed(1); d <- data.frame(x1 = rnorm(n), x2 = rnorm(n))
  for (k in seq_along(levels)) d[[paste0("f", k)]] <- factor(sample(levels[k], n, TRUE), levels = seq_len(levels[k]))
  d$y <- d$x1 - 0.5 * d$x2 + rnorm(n); for (k in seq_along(levels)) d$y <- d$y + rnorm(levels[k])[as.integer(d[[paste0("f", k)]])]
  d
}
sparse_chol <- function(form, d) \() { X <- sparse.model.matrix(form, d); solve(crossprod(X), crossprod(X, d$y))[2:3] }
d <- factor_set(1e5, 200)
run("one factor with 200 levels, 100,000 rows", 1e5, list(
  "lm()" = \() coef(lm(y ~ x1 + x2 + f1, d))[2:3],
  "sparse.model.matrix() + Cholesky (Matrix)" = sparse_chol(~ x1 + x2 + f1, d),
  "fixest::feols(y ~ x1 + x2 | f)" = \() coef(fixest::feols(y ~ x1 + x2 | f1, d)),
  "collapse::fwithin() + flm()" = \() collapse::flm(collapse::fwithin(d$y, d$f1), collapse::fwithin(as.matrix(d[1:2]), d$f1), method = "chol")))
d <- factor_set(1e6, c(5000, 100))
run("two factors with 5,000 and 100 levels, 1,000,000 rows", 1e6, setNames(list(
  sparse_chol(~ x1 + x2 + f1 + f2, d),
  \() coef(fixest::feols(y ~ x1 + x2 | f1 + f2, d)),
  \() in_session(\(d, threads) coef(fixest::feols(y ~ x1 + x2 | f1 + f2, d, nthreads = threads)), d, T4)),
  c("sparse.model.matrix() + Cholesky (Matrix)", "fixest::feols(y ~ x1 + x2 | f1 + f2)", "fixest::feols(), up to 4 threads")))
rm(d)

# Sparse model matrix: most cells are zero
sparse <- function(X, y) list(
  "Cholesky of crossprod(X) (Matrix)" = \() solve(crossprod(X), crossprod(X, y)),
  "glmnet::glmnet(lambda = 0)" = \() { f <- glmnet::glmnet(X[, -1], y, lambda = 0, control = list(thresh = 1e-14), standardize = FALSE); c(f$a0, as.vector(f$beta)) })
a <- sparse_set(2e4, 400, 0.01); D <- as.matrix(a$X)
run("1% of cells filled, 20,000 rows x 400 columns", 2e4, c(list("lm.fit() on the dense matrix" = \() lm.fit(D, a$y)$coefficients,
  "qr() of the sparse matrix (Matrix)" = \() qr.coef(qr(fresh(a$X)), a$y)), sparse(a$X, a$y)))
a <- sparse_set(3e5, 2000, 0.002)
run("0.2% of cells filled, 300,000 rows x 2,000 columns", 3e5, sparse(a$X, a$y))
