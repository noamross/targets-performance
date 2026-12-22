# Which fitting functions take the number of identical rows as weights? The same model is fitted to all rows and
# to the distinct rows with weights = count; estimates and standard errors are compared. No timing.
# Run from bench/: Rscript run_capped.R models/m7_counts.R
# Writes results/criteria.csv (last part) and results/counts.csv: `shift_in_se` is the largest change of an estimate, in standard errors of the full
# fit (for functions without standard errors: `max_diff` only); `se_low` and `se_high` are the smallest and
# largest ratio of a standard error to that of the full fit.
source("models/_models.R")
OUT <- "models/results/counts.csv"
PKGS <- c("mgcv", "survival", "MASS", "rpart", "sandwich", "glmnet")
set.seed(1); n <- 5000
d <- data.frame(a = sample(5, n, TRUE), b = sample(4, n, TRUE))
d$yes <- rbinom(n, 1, plogis(-1 + 0.4 * d$a - 0.3 * d$b)); d$count <- rpois(n, exp(0.3 * d$a - 0.2 * d$b))
d$num <- round(d$a - 0.5 * d$b + rnorm(n)); d$time <- sample(20, n, TRUE); d$event <- rbinom(n, 1, 0.7)
d$x <- sample(0:40, n, TRUE) / 40; d$wave <- round(0.3 * sin(2 * pi * d$x) + rnorm(n))
at <- unique(d[c("a", "b")]); at_x <- data.frame(x = 0:40 / 40)
distinct <- function(vars) { u <- aggregate(w ~ ., transform(d[vars], w = 1), sum); u[order(u$w), ] }

# `fit(data)` uses the column `w` as weights; on the full data every weight is 1
compare <- function(method, vars, fit, est = coef, se = function(m) sqrt(diag(vcov(m))), u = distinct(vars)) {
  pkg <- if (grepl("::", method)) sub("::.*", "", method) else NA
  if (!is.na(pkg) && !requireNamespace(pkg, quietly = TRUE)) { message("skipping ", method); return(invisible()) }
  full <- fit(transform(d, w = 1)); few <- fit(u)
  a <- as.vector(est(full)); b <- as.vector(est(few)); has_se <- !is.null(se)
  r <- if (has_se) as.vector(se(few)) / as.vector(se(full)) else NA
  row <- data.frame(topic = "models", task = "counts as weights", n = n, method = method, rows_fitted = nrow(u), max_diff = max(abs(a - b)),
    shift_in_se = if (has_se) max(abs(a - b) / as.vector(se(full))) else NA, se_low = min(r), se_high = max(r), packages = pkg_versions(Filter(\(p) requireNamespace(p, quietly = TRUE), PKGS)))
  message(sprintf("%-46s rows %4d  max diff %.1e  shift %.1e se  se ratio %.3f to %.3f", method, row$rows_fitted, row$max_diff, row$shift_in_se, row$se_low, row$se_high))
  write_result(cbind(row, bench_env()), OUT)
}
ab <- c("a", "b"); fitted_at <- function(m) as.vector(predict(m, at))
compare("glm(family = binomial)", c(ab, "yes"), \(x) glm(yes ~ a + b, binomial, x, weights = w))
compare("glm(family = poisson)", c(ab, "count"), \(x) glm(count ~ a + b, poisson, x, weights = w))
compare("glm(family = quasipoisson)", c(ab, "count"), \(x) glm(count ~ a + b, quasipoisson, x, weights = w))
compare("lm()", c(ab, "num"), \(x) lm(num ~ a + b, x, weights = w))
compare("nls()", c(ab, "num"), \(x) nls(num ~ p + q * a + r * b, x, start = list(p = 0, q = 1, r = 0), weights = w))
compare("loess()", c("a", "num"), \(x) loess(num ~ a, x, weights = w, degree = 1), est = \(m) predict(m, 1:5), se = \(m) predict(m, 1:5, se = TRUE)$se.fit)
compare("glmnet::glmnet(family = \"binomial\")", c(ab, "yes"), \(x) glmnet::glmnet(as.matrix(x[ab]), x$yes, "binomial", weights = x$w, lambda = c(0.1, 0.01, 0.001), control = list(thresh = 1e-12)), se = NULL)
compare("mgcv::gam(family = binomial)", c(ab, "yes"), \(x) mgcv::gam(yes ~ s(a, k = 4) + b, binomial, x, weights = w, method = "REML"), est = fitted_at, se = \(m) as.vector(predict(m, at, se.fit = TRUE)$se.fit))
curve <- \(x) mgcv::gam(wave ~ s(x), data = x, weights = w, method = "REML"); at_curve <- \(m) as.vector(predict(m, at_x)); se_curve <- \(m) as.vector(predict(m, at_x, se.fit = TRUE)$se.fit)
compare("mgcv::gam(family = gaussian)", c("x", "wave"), curve, est = at_curve, se = se_curve)
means <- aggregate(cbind(wave, w) ~ x, transform(d, w = 1), sum); means$wave <- means$wave / means$w
compare("mgcv::gam(family = gaussian) on group means", NULL, curve, est = at_curve, se = se_curve, u = means)
surv <- c(ab, "time", "event")
compare("survival::coxph()", surv, \(x) survival::coxph(survival::Surv(time, event) ~ a + b, x, weights = w))
compare("survival::coxph(ties = \"breslow\")", surv, \(x) survival::coxph(survival::Surv(time, event) ~ a + b, x, weights = w, ties = "breslow"))
compare("MASS::rlm()", c(ab, "num"), \(x) MASS::rlm(num ~ a + b, x, weights = w))
compare("MASS::rlm(wt.method = \"case\")", c(ab, "num"), \(x) MASS::rlm(num ~ a + b, x, weights = w, wt.method = "case"))
compare("rpart::rpart()", c(ab, "yes"), \(x) rpart::rpart(yes ~ a + b, x, weights = w, cp = 0.001), est = fitted_at, se = NULL)
compare("rpart::rpart(minsplit = 2, minbucket = 1)", c(ab, "yes"), \(x) rpart::rpart(yes ~ a + b, x, weights = w, cp = 0.001, minsplit = 2, minbucket = 1), est = fitted_at, se = NULL)
compare("sandwich::vcovHC() of a glm", c(ab, "yes"), \(x) glm(yes ~ a + b, binomial, x, weights = w), se = \(m) sqrt(diag(sandwich::vcovHC(m, "HC0"))))

# By how much do AIC and BIC favour the model with `b`? On all rows, on distinct rows, and BIC with the original number of rows
favour <- function(method, outcome, fit) {
  u <- distinct(c(ab, outcome)); by <- \(data, ic) ic(fit(paste(outcome, "~ a"), data)) - ic(fit(paste(outcome, "~ a + b"), data)); all <- transform(d, w = 1)
  row <- data.frame(topic = "models", task = "criteria on distinct rows", n = n, method = method, aic_all = by(all, AIC), aic_distinct = by(u, AIC),
    bic_all = by(all, BIC), bic_distinct = by(u, BIC), bic_repaired = by(u, \(m) AIC(m, k = log(sum(u$w)))), packages = "base")
  message(paste(method, paste(names(row)[5:9], signif(unlist(row[5:9]), 4), collapse = "  "))); write_result(cbind(row, bench_env()), "models/results/criteria.csv")
}
favour("glm(family = binomial)", "yes", \(f, x) glm(stats::as.formula(f), binomial, x, weights = w))
favour("glm(family = poisson)", "count", \(f, x) glm(stats::as.formula(f), poisson, x, weights = w))
favour("lm()", "num", \(f, x) lm(stats::as.formula(f), x, weights = w))
