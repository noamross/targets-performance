# Shared by the model-fitting benchmarks. Source from bench/: source("models/_models.R")
# Every package runs on one thread unless the method name says otherwise: workers
# of a pipeline should not start threads of their own. BLAS libraries read these variables
# when R starts, so the script starts itself again with them set.
if (Sys.getenv("BENCH_ONE_THREAD") != "1") {
  Sys.setenv(BENCH_ONE_THREAD = "1", OMP_NUM_THREADS = "1", OPENBLAS_NUM_THREADS = "1", VECLIB_MAXIMUM_THREADS = "1", MKL_NUM_THREADS = "1")
  quit(save = "no", status = system2(file.path(R.home("bin"), "Rscript"), shQuote(c(sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)[1]), commandArgs(TRUE)))))
}
source("_common.R")
suppressPackageStartupMessages(library(Matrix))
if (requireNamespace("fixest", quietly = TRUE)) { fixest::setFixest_nthreads(1); fixest::setFixest_notes(FALSE) }
if (requireNamespace("collapse", quietly = TRUE)) collapse::set_collapse(nthreads = 1)
T4 <- min(4L, bench_cores()) # methods named "up to 4 threads"
BLAS <- basename(extSoftVersion()[["BLAS"]]); if (!nzchar(BLAS)) BLAS <- "built in"
# Coefficients that agree this closely count as the same fit.
TOL <- 1e-6
dense_set <- function(n, p) {
  set.seed(1); X <- matrix(rnorm(n * p), n); X[, 1] <- 1
  list(X = X, y = drop(X %*% rnorm(p)) + rnorm(n))
}
sparse_set <- function(n, p, filled) {
  # cbind(): assigning a full column into a big sparse matrix takes minutes
  set.seed(1); X <- as(cbind(1, rsparsematrix(n, p - 1, filled)), "CsparseMatrix")
  list(X = X, y = as.vector(X %*% rnorm(p)) + rnorm(n))
}
# Value and times of body(data, threads) in an R session that may use that many OpenMP threads (this one uses one)
in_session <- function(body, data, threads) {
  environment(body) <- globalenv(); file <- tempfile(); on.exit(unlink(file))
  saveRDS(list(body = body, data = data, threads = threads), file, compress = FALSE)
  code <- "f <- commandArgs(TRUE); a <- readRDS(f); run <- function() a$body(a$data, a$threads); value <- run()
    saveRDS(structure(value, seconds = replicate(5, system.time(for (i in 1:5) run())[['elapsed']] / 5)), f)"
  processx::run(rscript_bin(), c("-e", code, file), env = c("current", OMP_NUM_THREADS = threads, R_LIBS = paste(normalizePath(.libPaths()), collapse = .Platform$path.sep)))
  readRDS(file)
}
# Matrix keeps a factorization inside the object; drop it so every repeat does the work
fresh <- function(X) { X@factors <- list(); X }
fmt_int <- function(x) format(x, big.mark = ",", scientific = FALSE, trim = TRUE)
