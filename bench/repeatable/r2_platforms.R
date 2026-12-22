# Is a result bit for bit the same on every machine? Each platform hashes the same computations;
# the site compares the hashes. No random input except in the random-number rows.
# Run from bench/: Rscript run_capped.R repeatable/r2_platforms.R
# results/platforms.csv: `hash` of the result, `value` its first number with 17 digits.
source("_common.R")
OUT <- "repeatable/results/platforms.csv"
n <- 1e5; x <- ((seq_len(n) * 7919) %% 100003) / 997; m <- matrix(x, ncol = 10); y <- ((seq_len(n) * 104729) %% 1000003) / 991
txt <- c("a", "B", "c", "A", "b", "C", "_x", "10", "9", "\u00e9", "e", "f", "Zoe", "zoe", "Zo\u00eb")
has <- \(p) requireNamespace(p, quietly = TRUE)
rows <- list()
add <- function(task, method, f) {
  v <- tryCatch(f(), error = function(e) { message(task, " / ", method, " failed: ", conditionMessage(e)); NULL }); if (is.null(v)) return(invisible())
  rows[[length(rows) + 1]] <<- data.frame(topic = "repeatable", task = task, n = length(v), method = method, hash = rlang::hash(v),
    value = if (is.numeric(v)) sprintf("%.17g", v[[1]]) else paste(utils::head(v, 6), collapse = " "), packages = if (grepl("::", method)) pkg_versions(sub("::.*", "", method)) else "base")
}
add("sum of 100,000 decimals", "sum(x)", \() sum(x))
if (has("collapse")) add("sum of 100,000 decimals", "collapse::fsum(x)", \() collapse::fsum(x))
if (has("Rfast")) add("sum of 100,000 decimals", "Rfast::colsums(matrix)", \() Rfast::colsums(matrix(x)))
add("mean", "mean(x)", \() mean(x)); if (has("collapse")) add("mean", "collapse::fmean(x)", \() collapse::fmean(x))
add("variance", "var(x)", \() var(x)); if (has("collapse")) add("variance", "collapse::fvar(x)", \() collapse::fvar(x))
add("row sums", "rowSums(m)", \() rowSums(m)); if (has("Rfast")) add("row sums", "Rfast::rowsums(m)", \() Rfast::rowsums(m))
add("running total", "cumsum(x)", \() cumsum(x)); if (has("collapse")) add("running total", "collapse::fcumsum(x)", \() collapse::fcumsum(x))
add("exponential and logarithm", "exp(x / 50)", \() exp(x / 50)); add("exponential and logarithm", "log(x + 1)", \() log(x + 1))
add("exponential and logarithm", "sqrt(x)", \() sqrt(x))
add("linear model", "coef(lm(y ~ m))", \() unname(coef(lm(y[1:1e4] ~ m)))); add("linear model", "crossprod(m)", \() crossprod(m))
add("quantiles", "quantile(x)", \() unname(quantile(x)))
add("sort text", "sort(txt)", \() sort(txt)); add("sort text", "sort(txt, method = \"radix\")", \() sort(txt, method = "radix"))
if (has("dplyr")) add("sort text", "dplyr::arrange()", \() dplyr::arrange(data.frame(t = txt), t)$t)
add("random numbers after set.seed(1)", "runif(1000)", \() { set.seed(1); runif(1000) }); add("random numbers after set.seed(1)", "rnorm(1000)", \() { set.seed(1); rnorm(1000) })
add("random numbers after set.seed(1)", "sample(1000)", \() { set.seed(1); sample(1000) })
# Rounding as a cure: 10 significant digits
add("row sums", "signif(rowSums(m), 10)", \() signif(rowSums(m), 10)); add("linear model", "signif(coef(lm(y ~ m)), 10)", \() signif(unname(coef(lm(y[1:1e4] ~ m))), 10))
out <- do.call(rbind, rows); print(out[c("task", "method", "hash", "value")], right = FALSE)
write_result(cbind(out, bench_env(), locale = Sys.getlocale("LC_COLLATE"), long_double_bytes = .Machine$sizeof.longdouble), OUT)
