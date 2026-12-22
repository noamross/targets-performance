# Logistic regression: which package? (Fitting on collapsed rows is in m5_weights.R.)
# Run from bench/: Rscript run_capped.R models/m2_glm.R
# Tasks (results/glm.csv). The value compared is the vector of coefficients.
source("models/_models.R")
OUT <- "models/results/glm.csv"
PKGS <- c("fastglm", "speedglm", "fixest", "parglm", "Rfast")
run <- function(task, n, methods) { message(task); time_methods("models", task, n, methods, OUT, PKGS, tolerance = TOL, value = \(v) unname(as.vector(v)), notes = paste("BLAS", BLAS)) }

n <- 3e5; a <- dense_set(n, 20); set.seed(2); y <- rbinom(n, 1, plogis(drop(a$X %*% c(-1, rnorm(19, 0, 0.3)))))
run("logistic, 300,000 rows x 20 columns", n, setNames(list(
  \() coef(glm(y ~ a$X - 1, binomial)),
  \() glm.fit(a$X, y, family = binomial())$coefficients,
  \() fastglm::fastglm(a$X, y, family = binomial(), method = 2)$coefficients,
  \() speedglm::speedglm.wfit(y, a$X, family = binomial())$coefficients,
  \() fixest::feglm.fit(y, a$X, family = binomial(), nthreads = 1)$coefficients,
  \() Rfast::glm_logistic(a$X[, -1], y)$be,
  \() parglm::parglm.fit(a$X, y, family = binomial(), control = parglm::parglm.control(nthreads = T4))$coefficients),
  c("glm()", "glm.fit()", "fastglm::fastglm(method = 2)", "speedglm::speedglm.wfit()", "fixest::feglm.fit()", "Rfast::glm_logistic()", "parglm::parglm.fit(), up to 4 threads")))
