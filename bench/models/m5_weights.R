# Collapse identical rows and fit with weights: same model, far fewer rows. (Which functions read weights as counts
# is in m7_counts.R.)
# Run from bench/: Rscript run_capped.R models/m5_weights.R
# Tasks (results/weights.csv, seconds including the collapsing step; coefficients compared) and
# results/weights_check.csv: what happens to coefficients and standard errors.
source("models/_models.R")
OUT <- "models/results/weights.csv"; CHECK <- "models/results/weights_check.csv"
PKGS <- c("collapse", "glmnet", "fastglm", "mgcv")
run <- function(task, n, methods, tolerance = TOL) { message(task); time_methods("models", task, n, methods, OUT, PKGS, tolerance = tolerance, value = \(v) unname(as.vector(v)), notes = paste("BLAS", BLAS)) }
# Distinct rows of a data frame with their number: aggregate() is base R, collapse::fcount() much faster
distinct_base <- function(d) aggregate(n ~ ., transform(d, n = 1), sum)
distinct <- function(d) if (requireNamespace("collapse", quietly = TRUE)) collapse::fcount(d, name = "n") else distinct_base(d)
check <- function(model, method, fit, full, se = sqrt(diag(vcov(fit)))) {
  row <- data.frame(topic = "models", task = model, n = stats::nobs(full), method = method, rows_fitted = nrow(model.matrix(fit)),
    max_coef_diff = max(abs(coef(fit) - coef(full))), max_shift_in_se = max(abs(coef(fit) - coef(full)) / sqrt(diag(vcov(full)))), se_ratio = stats::median(se / sqrt(diag(vcov(full)))),
    aic_diff = AIC(fit) - AIC(full), df_residual = df.residual(fit), notes = "", packages = "stats")
  print(row[c("task", "method", "rows_fitted", "max_coef_diff", "max_shift_in_se", "se_ratio", "aic_diff", "df_residual")]); write_result(cbind(row, bench_env()), CHECK)
}

# Logistic, categorical predictors: 200 combinations x 2 outcomes = at most 400 distinct rows
n <- 5e5; set.seed(1)
d <- data.frame(f1 = factor(sample(5, n, TRUE)), f2 = factor(sample(4, n, TRUE)), f3 = factor(sample(10, n, TRUE)))
d$y <- rbinom(n, 1, plogis(-1 + 0.2 * as.integer(d$f1) - 0.1 * as.integer(d$f3)))
form <- y ~ f1 + f2 + f3
counts <- function() aggregate(cbind(yes = y, no = 1 - y) ~ f1 + f2 + f3, d, sum)
run("logistic, 500,000 rows of which 400 are distinct", n, list(
  "glm() on all rows" = \() coef(glm(form, binomial, d)),
  "glm(weights = n) on distinct rows" = \() coef(glm(form, binomial, distinct(d), weights = n)),
  "glm(weights = n) on distinct rows, aggregate()" = \() coef(glm(form, binomial, distinct_base(d), weights = n)),
  "glm(cbind(yes, no)) on counts per combination" = \() coef(glm(cbind(yes, no) ~ f1 + f2 + f3, binomial, counts())),
  "fastglm::fastglm() on all rows" = \() fastglm::fastglm(model.matrix(form, d), d$y, family = binomial(), method = 2)$coefficients))
full <- glm(form, binomial, d)
check("logistic", "glm(weights = n) on distinct rows", glm(form, binomial, distinct(d), weights = n), full)
check("logistic", "glm(cbind(yes, no)) on counts", glm(cbind(yes, no) ~ f1 + f2 + f3, binomial, counts()), full)
if (requireNamespace("glmnet", quietly = TRUE)) {
  lam <- exp(seq(log(0.1), log(0.001), length.out = 50)); X <- model.matrix(form, d)[, -1]
  run("lasso logistic path, same data", n, list(
    "glmnet::glmnet() on all rows" = \() as.matrix(glmnet::glmnet(X, d$y, "binomial", lambda = lam, control = list(thresh = 1e-12))$beta),
    "glmnet::glmnet(weights = n) on distinct rows" = \() { u <- distinct(d); as.matrix(glmnet::glmnet(model.matrix(form, u)[, -1], u$y, "binomial", weights = u$n, lambda = lam, control = list(thresh = 1e-12))$beta) }))
}
rm(X)

# Linear, continuous outcome: rows differ in y, so collapse to the mean of y per combination of predictors
n <- 1e6; set.seed(2)
d <- data.frame(f1 = factor(sample(20, n, TRUE)), f2 = factor(sample(10, n, TRUE)), x = sample(5, n, TRUE))
d$y <- as.integer(d$f1) / 10 - as.integer(d$f2) / 5 + 0.3 * d$x + rnorm(n)
form <- y ~ f1 + f2 + x
means_base <- function() aggregate(cbind(y, n, y2) ~ f1 + f2 + x, transform(d, n = 1, y2 = y^2), sum) |> transform(y = y / n)
means <- function() {
  if (!requireNamespace("collapse", quietly = TRUE)) return(means_base())
  g <- collapse::GRP(d, c("f1", "f2", "x")); data.frame(g$groups, y = collapse::fmean(d$y, g, use.g.names = FALSE), n = g$group.sizes, y2 = collapse::fsum(d$y^2, g, use.g.names = FALSE))
}
run("linear, 1,000,000 rows, 1,000 distinct predictor rows", n, list(
  "lm() on all rows" = \() coef(lm(form, d)),
  "lm(weights = n) on group means" = \() coef(lm(form, means(), weights = n)),
  "lm(weights = n) on group means, aggregate()" = \() coef(lm(form, means_base(), weights = n))))
full <- lm(form, d); m <- means(); w <- lm(form, m, weights = n)
check("linear", "lm(weights = n) on group means, as printed", w, full)
# Add the spread inside each group back in: residual sum of squares = between groups + within groups
rss <- sum(m$n * residuals(w)^2) + sum(m$y2 - m$n * m$y^2); s2 <- rss / (n - length(coef(w)))
check("linear", "the same, with the residual variance corrected", w, full, se = sqrt(diag(summary(w)$cov.unscaled) * s2))

# With few groups the uncorrected standard errors are a matter of luck: 200 data sets of 3,000 rows in 6 groups
ratio <- replicate(200, { s <- data.frame(g = rep(1:6, 500), y = rnorm(3000)); u <- data.frame(g = 1:6, y = tapply(s$y, s$g, mean), n = 500)
  summary(lm(y ~ g, u, weights = n))$coefficients[2, 2] / summary(lm(y ~ g, s))$coefficients[2, 2] })
for (q in c(0.05, 0.95)) write_result(cbind(data.frame(topic = "models", task = "linear, 6 groups", n = 3000, method = sprintf("as printed, %s 5%% of 200 data sets", if (q < 0.5) "lowest" else "highest"), rows_fitted = 6,
  max_coef_diff = NA, max_shift_in_se = NA, se_ratio = unname(quantile(ratio, q)), aic_diff = NA, df_residual = 4, notes = "", packages = "stats"), bench_env()), CHECK)

# Continuous predictors: put them on a grid first, then rows repeat. Approximate; the grid decides how much.
grid <- function(v, bins) { r <- range(v); w <- diff(r) / bins; r[1] + w * (pmin(floor((v - r[1]) / w), bins - 1) + 0.5) }
n <- 5e5; set.seed(3); d <- data.frame(a = runif(n), b = rnorm(n)); d$y <- rbinom(n, 1, plogis(-1 + 2 * d$a - 0.5 * d$b))
cells <- function(bins) distinct(data.frame(a = grid(d$a, bins), b = grid(d$b, bins), y = d$y))
BINS <- c(200, 50, 10)
run("logistic, 2 continuous predictors, 500,000 rows", n, c(list("glm() on all rows" = \() coef(glm(y ~ a + b, binomial, d))),
  setNames(lapply(BINS, \(k) \() coef(glm(y ~ a + b, binomial, cells(k), weights = n))), sprintf("%d bins per predictor, glm(weights = n)", BINS))), tolerance = 0.01)
full <- glm(y ~ a + b, binomial, d)
for (k in BINS) check("logistic, 2 continuous predictors", sprintf("%d bins per predictor, weights", k), glm(y ~ a + b, binomial, cells(k), weights = n), full)

# The same on a slow model: smooth terms. mgcv::bam(discrete = TRUE) puts predictors on a grid by itself.
n <- 1e5; set.seed(4); d <- data.frame(a = runif(n), b = runif(n)); d$y <- rbinom(n, 1, plogis(sin(6 * d$a) + d$b^2 - 0.5))
at <- expand.grid(a = seq(0.02, 0.98, length.out = 25), b = seq(0.02, 0.98, length.out = 25)); smooth <- y ~ s(a) + s(b)
p <- function(m) as.vector(predict(m, at, type = "response"))
run("logistic with 2 smooth terms, 100,000 rows (compares fitted probabilities)", n, list(
  "mgcv::gam() on all rows" = \() p(mgcv::gam(smooth, binomial, d, method = "REML")),
  "mgcv::gam(weights = n), 100 bins per predictor" = \() p(mgcv::gam(smooth, binomial, cells(100), weights = n, method = "REML")),
  "mgcv::gam(weights = n), 30 bins per predictor" = \() p(mgcv::gam(smooth, binomial, cells(30), weights = n, method = "REML")),
  "mgcv::bam(discrete = TRUE)" = \() p(mgcv::bam(smooth, binomial, d, discrete = TRUE))), tolerance = 0.005)
