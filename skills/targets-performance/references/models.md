# Fitting models faster


**When this matters.** A profile shows `lm()`, `glm()`, `gam()`, `glmnet()` or thousands of small fits. Work in this order: fit fewer rows, share the work between fits, then choose the solver by the shape of the data. Everything here fits the *same* model. Replacing one model by another (`gam()` by `bam()`, least squares by a lasso) is the user's decision; offer it separately and as a changed output.

Compare coefficients **and** standard errors with the old fit on the full data. Drop rows with missing values first (`d[complete.cases(d[vars]), ]`): `lm()` and `glm()` do it silently, most of the faster functions do not.

## Fit fewer rows: identical rows and weights

Rows that repeat (categories, counts, ages, rounded measurements) need to be fitted only once, with a weight that says how often they occur:

``` r
# yes/no outcome or counts: distinct rows, the outcome included
u <- collapse::fcount(d, f1, f2, y, name = "n")          # or aggregate(n ~ f1 + f2 + y, transform(d, n = 1), sum), slower
fit <- glm(y ~ f1 + f2, family = binomial, data = u, weights = n)

# numeric outcome: mean of the outcome per combination of predictors
g <- collapse::GRP(d, c("f1", "x"))
u <- data.frame(g$groups, n = g$group.sizes, y = collapse::fmean(d$y, g, use.g.names = FALSE))
fit <- lm(y ~ f1 + x, data = u, weights = n)
rss <- sum(u$n * residuals(fit)^2) + sum(d$y^2) - sum(u$n * u$y^2)   # add the spread inside the groups
se <- sqrt(diag(summary(fit)$cov.unscaled) * rss / (nrow(d) - length(coef(fit))))
```

| fit | all rows | collapsed | speedup | CI: lowest to highest (platforms) |
|:---|:---|:---|:---|:---|
| logistic, 500,000 rows, 400 distinct | 1.0 s | 4 ms | 246x | 146x to 261x (9) |
| lasso path (`glmnet`), same data | 2.8 s | 4 ms | 735x | 650x to 1,267x (9) |
| linear, 1,000,000 rows, 1,000 groups | 865 ms | 12 ms | 75x | 39x to 72x (9) |
| logistic, 2 continuous predictors, 200 bins each: coefficients move by up to 0.051 standard errors | 370 ms | 48 ms | 7.7x | 4.6x to 7.8x (9) |
| logistic, 2 continuous predictors, 50 bins each: coefficients move by up to 0.58 standard errors | 370 ms | 20 ms | 19x | 10x to 21x (9) |
| logistic, 2 continuous predictors, 10 bins each: coefficients move by up to 12 standard errors | 370 ms | 18 ms | 21x | 11x to 28x (9) |

Source: benchmark results `models/weights.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-22). Counting the rows is included in the time.

- **Continuous predictors** repeat only after rounding. Fit with one grid and with bins half as wide: if the coefficients move by a small part of a standard error, the grid is fine enough. More rows need a finer grid. It is a changed output: report it.
- **Standard errors of `lm()` on group means** rest on the differences between groups only: 0.4% too small with 1,000 groups, but with 6 groups below 0.45 or above 1.53 times the right ones in a tenth of 200 simulations. The last two lines of the code repair them.
- For cross-validation or the bootstrap, split or resample the original rows first and collapse each part.

**Not every function reads a weight as a count.** The same models on all rows and on the distinct rows, with counts as weights:

| function | coefficients or predictions | standard errors |
|:---|:---|:---|
| `glm(family = binomial)` | same | same |
| `glm(family = poisson)` | same | same |
| `glm(family = quasipoisson)` | same | **up to 6 times too large** |
| `lm()` | same | **up to 6 times too large** |
| `nls()` | same | **up to 6 times too large** |
| `loess()` | same | **up to 12 times too large** |
| `glmnet::glmnet(family = "binomial")` | same |  |
| `mgcv::gam(family = binomial)` | nearly the same | same |
| `mgcv::gam(family = gaussian)` | **differ** by up to 5.7 standard errors | **up to 3 times too large** |
| `mgcv::gam(family = gaussian) on group means` | nearly the same | nearly the same |
| `survival::coxph()` | nearly the same | same |
| `survival::coxph(ties = "breslow")` | same | same |
| `MASS::rlm()` | **differ** by up to 0.4 standard errors | **up to 7 times too large** |
| `MASS::rlm(wt.method = "case")` | nearly the same | same |
| `rpart::rpart()` | **differ** |  |
| `rpart::rpart(minsplit = 2, minbucket = 1)` | same |  |
| `sandwich::vcovHC() of a glm` | same | **up to 11 times too large** |

Source: benchmark results `models/counts.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-22). 5,000 rows.

- `lm()`, `nls()` and every `glm()` family with an estimated dispersion (gaussian, Gamma, quasi) take the number of distinct rows for the number of observations. If the outcome is one of the columns that define a row, `se * sqrt(df.residual(fit) / (sum(u$n) - length(coef(fit))))` repairs them.
- `gam()` with a numeric outcome also uses that number to choose the smoothness, so the curve itself changes. Fit group means.
- `rpart()` applies `minsplit` and `minbucket` to rows, not weights. Robust (sandwich) errors need the original rows.
- **AIC and BIC.** For `glm()` with a yes/no outcome or counts AIC is right and BIC is not (support for a second predictor: 118.2 instead of 113.4); `AIC(fit, k = log(sum(u$n)))` is. For `lm()` on distinct rows neither can be used (33 instead of 1,306): fit group means, and compare only models that are fitted to the same means.

## Share work between fits

| job | instead of | use | speedup | CI: lowest to highest (platforms) |
|:---|:---|:---|:---|:---|
| 200 outcomes, the same predictors | one `lm()` per outcome | `.lm.fit(X, Y)` with a matrix of outcomes | 4.9x | 5.1x to 8.9x (9) |
| same | same | `lm(Y ~ x1 + x2, d)`: simpler, but hardly faster on some platforms | 2.2x | 1.1x to 2.4x (9) |
| 500 refits on resampled rows | `lm(formula, d[i, ])` | `model.matrix()` once, then `.lm.fit(X[i, ], y[i])` | 6.3x | 5.6x to 16x (9) |
| same | same | `w <- tabulate(i, nrow(X)); solve(crossprod(X, w * X), crossprod(X, w * y))` | 8.5x | 8.7x to 23x (9) |

Source: benchmark results `models/repeated.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-22).

- With a matrix of outcomes, `lm()` drops every row in which any outcome is missing, and `.lm.fit()` stops.
- `.lm.fit()` checks nothing. When a resample misses a level of a factor, it returns the coefficients in another order, without a warning: use the result only if `fit$rank == ncol(X)`.

## Linear models: solver by shape

| data | tested | usual | fastest | speedup | CI: lowest to highest (platforms) |
|:---|:---|:---|:---|:---|:---|
| many rows, few columns | dense, 1,000,000 rows x 10 columns | `lm()` 245 ms | `RcppEigen::fastLmPure(method = 2)` 14 ms | 18x | 11x to 18x (9) |
| more columns | dense, 30,000 rows x 200 columns | `lm()` 874 ms | `RcppEigen::fastLmPure(method = 2)` 28 ms | 31x | 5.8x to 24x (9) |
| nearly as many columns as rows | dense, 2,000 rows x 800 columns | `lm()` 660 ms | `RcppEigen::fastLmPure(method = 2)` 42 ms | 16x | 1.6x to 17x (9) |
| many small fits | 2,000 separate fits of 100 rows x 5 columns | `lm()` 336 ms | `.lm.fit()` 12 ms | 29x | 31x to 68x (9) |
| a factor with many levels | one factor with 200 levels, 100,000 rows | `lm()` 2.8 s | `collapse::fwithin() + flm()` 2 ms | 1,244x | 222x to 885x (9) |
| two factors with very many levels | two factors with 5,000 and 100 levels, 1,000,000 rows | `sparse.model.matrix() + Cholesky (Matrix)` 358 ms | `fixest::feols(y ~ x1 + x2 \| f1 + f2)` 131 ms | 2.7x | 2.1x to 6.3x (9) |
| mostly zeros | 1% of cells filled, 20,000 rows x 400 columns | `lm.fit() on the dense matrix` 2.0 s | `Cholesky of crossprod(X) (Matrix)` 14 ms | 150x | 35x to 174x (9) |

Source: benchmark results `models/linear.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-22). One BLAS thread, R's reference BLAS. Coefficients agreed to within 1e-6; with factors, only the slopes were compared.

- **Dense data: the winner depends on R's BLAS**, which `machine_profile.R` names. RcppEigen brings its own routines; `lm()`, `crossprod()`, collapse and most other packages use R's BLAS. With the reference BLAS (4 CI platforms, among them Windows and macOS as installed), `fastLmPure(method = 2)` took at most 1.0x the time of the fastest method on the three dense shapes, `collapse::flm(method = "chol")` up to 22x. With OpenBLAS or Accelerate (5 platforms) it was at most 1.2x for `collapse::flm(method = "chol")` and up to 4.8x for `fastLmPure(method = 2)`. With many columns a faster BLAS also speeds up `lm()` itself (`environment.md`), without a change of code.
- The solvers got a finished model matrix. From a data frame, `model.matrix()` takes time as well, so the gain is smaller.
- To remove the effect of factors whose coefficients nobody needs: `fixest::feols(y ~ x1 + x2 | f1 + f2, d)`. If they are needed, keep the model matrix sparse: `X <- Matrix::sparse.model.matrix(~ x1 + f1, d); Matrix::solve(Matrix::crossprod(X), Matrix::crossprod(X, d$y))`.
- The fast functions return coefficients, not an `lm` object. Check what downstream targets call on the fit.

**Accuracy.** `lm()`, `.lm.fit()` and `fastLmPure(method = 0)` use a QR decomposition; most fast functions solve the normal equations with a Cholesky decomposition and lose digits when columns are nearly copies of each other. When a column is an exact copy or sum of others (an intercept next to a 0/1 column for every level), `lm()` returns `NA` for it, while they stop or return other coefficients, often without a warning. Largest error of a coefficient whose true value is known:

| function | `rcond(crossprod(X))` 1e-01 | `rcond(crossprod(X))` 2e-07 | `rcond(crossprod(X))` 2e-13 |
|:---|:---|:---|:---|
| `.lm.fit()` | 4e-15 | 4e-14 | 2e-12 |
| `RcppEigen::fastLmPure(method = 0)` | 1e-15 | 5e-15 | 2e-12 |
| `RcppEigen::fastLmPure(method = 2)` | 7e-16 | 2e-10 | 2e-04 |
| `collapse::flm(method = "chol")` | 1e-14 | 3e-09 | 8e-03 |
| `chol() of crossprod(X)` | 1e-14 | 3e-09 | 8e-03 |
| `fixest::feols.fit()` | 1e-14 | 3e-09 | 8e-03 |
| `glmnet::glmnet(lambda = 0)` | 1e-07 | did not converge | 5e-01 |

Source: benchmark results `models/accuracy.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-22). Check `rcond(crossprod(X))` before you use a Cholesky solver; below about 1e-10 stay with `lm()`. `glmnet(lambda = 0)` is not made for unpenalized fits.

## Penalized and logistic models

A path of 100 lasso penalties:

| function | 100,000 x 200 | 5,000 x 5,000 | 1,000 x 20,000 |
|:---|:---|:---|:---|
| `glmnet::glmnet()` | 171 ms | 1.0 s | 490 ms |
| `adelie::grpnet()` | 842 ms | 1.3 s | 806 ms |
| `biglasso::biglasso()` | 2.2 s | 5.0 s | 1.8 s |
| `oem::oem()` | 115 ms | not run | not run |
| `picasso::picasso()` | 236 ms | 1.1 s | 547 ms |
| `ncvreg::ncvreg(penalty = "lasso")` | 1.9 s | 3.2 s | 1.7 s |

Source: benchmark results `models/penalized.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-22). `oem` suits only data with many more rows than columns.

- `glmnet` took at most 1.5x the time of the fastest package on every shape (on the CI platforms at most 1.7x): keep it. Give it a sparse matrix when most cells are zero (574 ms for 50,000 x 5,000 with 1% filled). Other packages are for other needs, such as group penalties in `adelie`[^1] or data larger than memory in `biglasso`[^2].
- Logistic regression, 300,000 rows x 20 columns: `glm()` 854 ms, `fastglm::fastglm(method = 2)` 125 ms (2.7x to 10x faster on 9 CI platforms). If rows repeat, collapsing them saves more.

## In a pipeline

- Put many quick fits into one target; each target costs time of its own (`branching.md`). Split by model or region when single fits take seconds.
- Return what later targets use (coefficients, predictions, a trimmed model). A fit carries its data: `storage-formats.md`, "Models and plots".
- One thread per fit when several workers run (`parallelism.md`); MCMC and other iterative fits follow the same rule.

## Traps

- The ranking of solvers depends on the processor and the BLAS library (`environment.md`). Repeat a comparison on the user's machine before you rely on a small difference.
- Weights that are not counts (survey weights, inverse variances) must not be mixed with counts.
- R², residual degrees of freedom and residual plots of a collapsed fit describe the collapsed rows.
- A faster solver changes the last digits: use `all.equal()` with a stated tolerance, and expect `tar_snapshot.R compare` to flag the target.

[^1]: Source: <https://arxiv.org/abs/2405.08631> (retrieved 2026-12-22; solve the group lasso and the group elastic net for generalized linear models along a regularization path).

[^2]: Source: <https://journal.r-project.org/articles/RJ-2021-001/index.html> (retrieved 2026-12-22; It utilizes memory-mapped files to store the massive data on the disk, only reading data into memory when necessary during model fitting.).
