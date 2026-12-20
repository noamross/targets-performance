# Fitted models as stored objects: what a model drags into the store, and what
# removing it costs. One lm and one glm, each stored (qs2, 1 thread) as fitted
# and after four ways of shrinking it.
# Run from bench/: Rscript run_capped.R storage/s6_models.R
# Results: storage/results/models.csv (tasks <model>_write, <model>_read).
source("storage/_storage.R")
OUT <- "storage/results/models.csv"
HAVE_BUTCHER <- requireNamespace("butcher", quietly = TRUE)
if (!HAVE_BUTCHER) message("butcher not installed: skipping the axe_env and butcher variants")
N <- 2e5L
PKGS <- c("qs2", if (HAVE_BUTCHER) "butcher")
set.seed(8)
raw <- data.frame(y = rnorm(N), b = rbinom(N, 1, 0.5), x1 = rnorm(N), x2 = rnorm(N), x3 = rnorm(N), x4 = rnorm(N))
newdata <- raw[1:1000, ]

# How a target function often looks: prepare data, fit, return the fit. The
# formula is created here, so the fit keeps this frame (d and scratch) alive.
fit_in_function <- function(raw, kind, ...) {
  d <- transform(raw, x1 = x1 * 2)
  scratch <- cumsum(d$x2)  # an intermediate nobody needs afterwards
  if (kind == "lm") lm(y ~ x1 + x2 + x3 + x4, data = d, ...) else glm(b ~ x1 + x2 + x3 + x4, data = d, family = binomial(), ...)
}
# Same fit, but the formula's environment is the global one, which is stored
# as a reference: the function frame is not kept.
fit_clean_env <- function(raw, kind, ...) {
  d <- transform(raw, x1 = x1 * 2)
  scratch <- cumsum(d$x2)
  f <- stats::as.formula(if (kind == "lm") "y ~ x1 + x2 + x3 + x4" else "b ~ x1 + x2 + x3 + x4", env = globalenv())
  if (kind == "lm") lm(f, data = d, ...) else glm(f, data = d, family = binomial(), ...)
}
works <- function(expr) tryCatch({ r <- suppressWarnings(expr); length(r) > 0 }, error = function(e) FALSE)

for (kind in c("lm", "glm")) {
  fit <- fit_in_function(raw, kind)
  variants <- c(
    list(as_fitted = fit),
    if (HAVE_BUTCHER) list(axe_env = butcher::axe_env(fit), butcher = butcher::butcher(fit)),
    list(clean_formula_env = fit_clean_env(raw, kind),
         clean_formula_env_model_FALSE = fit_clean_env(raw, kind, model = FALSE)))
  ref <- predict(fit, newdata)
  info <- lapply(variants, function(v) data.frame(
    object_mb = round(length(serialize(v, NULL)) / 2^20, 2),
    identical_to_ref = identical(predict(v, newdata), ref),
    summary_works = works(utils::capture.output(summary(v))),
    fitted_works = works(fitted(v)),
    residuals_works = works(residuals(v)),
    butcher_disabled = paste(attr(v, "butcher_disabled"), collapse = " ")))
  td <- file.path(SCRATCH, paste0("models_", kind)); dir.create(td, showWarnings = FALSE)
  paths <- setNames(file.path(td, paste0(names(variants), ".qs2")), names(variants))
  for (m in names(variants)) qs2::qs_save(variants[[m]], paths[[m]], nthreads = 1)
  wm <- bench::mark(exprs = setNames(lapply(names(variants), \(m) bquote(qs2::qs_save(variants[[.(m)]], paths[[.(m)]], nthreads = 1))), names(variants)),
                    iterations = ITER, check = FALSE, memory = FALSE, env = environment())
  rm_ <- bench::mark(exprs = setNames(lapply(names(variants), \(m) bquote({ r <- qs2::qs_read(paths[[.(m)]], nthreads = 1); NULL })), names(variants)),
                     iterations = ITER, check = FALSE, memory = FALSE, env = environment())
  for (op in c("write", "read")) {
    mk <- if (op == "write") wm else rm_
    med <- as.numeric(mk$median); meth <- as.character(mk$expression)
    out <- data.frame(topic = "storage", task = paste0(kind, "_", op), n = N, method = meth, median_s = med, ratio_to_fastest = med / min(med),
                      n_itr = mk$n_itr, file_mb = round(file.size(paths[meth]) / 2^20, 2), do.call(rbind, info[meth]),
                      notes = "qs2, 1 thread; identical_to_ref = predict() on 1000 new rows identical to the model as fitted", packages = pkg_versions(PKGS))
    write_result(cbind(out, bench_env()), OUT)
  }
  unlink(td, recursive = TRUE)
}
d <- utils::read.csv(OUT)
print(d[, c("task", "method", "median_s", "file_mb", "object_mb", "identical_to_ref", "summary_works", "fitted_works", "residuals_works", "butcher_disabled")], row.names = FALSE, right = FALSE)
