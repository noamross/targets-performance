# Runs the code blocks of the skill's references that readers copy, on small data.
# Run from bench/: Rscript tests/test_references.R   (prints "ok" or stops; cases whose packages are missing are skipped)
source("_common.R")
suppressPackageStartupMessages(library(targets)); set.seed(1)
Sys.setenv(TAR_ASK = "false", R_LIBS = paste(.libPaths(), collapse = .Platform$path.sep)) # workers find the optional packages too
skill <- normalizePath("../skills/targets-performance", "/")
pages <- lapply(stats::setNames(nm = sub("\\.qmd$", "", list.files("../references", "\\.qmd$"))), \(p) readLines(file.path("../references", paste0(p, ".qmd"))))
# The ```r block of a page that contains `mark`
block <- function(page, mark) {
  l <- pages[[page]]; open <- grep("^\\s*```r\\s*$", l)
  b <- lapply(open, \(i) { end <- i + which(grepl("^\\s*```\\s*$", l[(i + 1):length(l)]))[1]; l[(i + 1):(end - 1)] })
  hit <- Filter(\(x) any(grepl(mark, x, fixed = TRUE)), b)
  if (length(hit) != 1) stop(length(hit), " code blocks in ", page, " contain: ", mark, call. = FALSE)
  hit[[1]]
}
run <- function(code, ...) { e <- list2env(list(...), parent = globalenv()); out <- utils::capture.output(eval(parse(text = code, keep.source = FALSE), e)); e }
# Definitions first, then the targets of a block in a list
as_pipeline <- function(code) { x <- as.list(parse(text = code, keep.source = FALSE)); def <- vapply(x, \(e) identical(e[[1]], quote(`<-`)), NA); text <- \(e) paste(deparse(e), collapse = "\n"); c(vapply(x[def], text, ""), "list(", paste(vapply(x[!def], text, ""), collapse = ",\n"), ")") }
build <- function(...) {
  writeLines(c("library(targets)", ...), "_targets.R"); utils::capture.output(tar_make(reporter = "silent"), type = "message")
  p <- tar_progress(); stopifnot(p$progress %in% c("completed", "skipped")); p$name[p$progress == "completed"]
}
with_env <- function(name, value, expr) { do.call(Sys.setenv, stats::setNames(list(value), name)); on.exit(Sys.unsetenv(name)); expr }

cases <- list(
  "collapse: models, identical rows and weights" = function() {
    code <- block("models", "collapse::GRP"); second <- grep("^# numeric outcome", code); n <- 5000
    d <- data.frame(f1 = sample(letters[1:3], n, TRUE), f2 = sample(letters[1:3], n, TRUE), x = sample(5, n, TRUE)); d$y <- stats::rbinom(n, 1, 0.3 + 0.2 * (d$f1 == "a"))
    e <- run(code[seq_len(second - 1)], d = d); full <- glm(y ~ f1 + f2, binomial, d)
    stopifnot(all.equal(coef(e$fit), coef(full), tolerance = 1e-6), all.equal(vcov(e$fit), vcov(full), tolerance = 1e-3))
    d$y <- d$x + stats::rnorm(n); e <- run(code[second:length(code)], d = d); full <- lm(y ~ f1 + x, d)
    stopifnot(all.equal(coef(e$fit), coef(full)), all.equal(e$se, sqrt(diag(vcov(full)))))
  },
  "nanoparquet, duckdb: shared-inputs, one parquet file" = function() {
    build("make_big <- function() data.frame(id = 1:10, key = rep(c('a', 'b'), 5), x1 = 1:10, x2 = 1, other = 'z')", block("shared-inputs", "read_part(big_file"))
    stopifnot(tar_read(total_a)[["x1"]] == 25, identical(names(tar_read(cols)), c("x1", "x2")))
  },
  "mori, qs2: shared-inputs, shared memory" = function() {
    build("make_big <- function() data.frame(x = 1:1e5 / 7); summarise_a <- function(d) sum(d$x); summarise_b <- function(d) transform(d, z = 1)", sub("R/formats.R", file.path(skill, "scripts/formats.R"), block("shared-inputs", "format_qs_shared,"), fixed = TRUE))
    read <- callr::r(\(d) { setwd(d); list(targets::tar_read(a), targets::tar_read(b)$x) }, list(getwd()), env = c(callr::rcmd_safe_env(), TAR_ASK = "false")) # a new session: real data, not the name of a region
    stopifnot(identical(read[[2]], 1:1e5 / 7), identical(read[[1]], sum(1:1e5 / 7)))
  },
  "nanoparquet: iteration, content hash in the file name" = function() {
    code <- as_pipeline(block("iteration", "tools::md5sum")); build("make_big <- function() data.frame(x = 1:3)", code); one <- tar_read(big_file)
    build("make_big <- function() data.frame(x = 1:4)", code); stopifnot(file.exists(one), tar_read(big_file) != one, length(list.files("data")) == 2)
  },
  "tarchetypes: iteration, fetch on request" = function() {
    code <- \(v) c(sprintf("download_data <- function(as_of) %d", v), "list(", block("iteration", "tar_cue_force"), ")")
    build(code(1)); stopifnot(!length(build(code(2))), tar_read(raw) == 1)
    stopifnot(with_env("UPDATE", "1", "raw" %in% build(code(2))), tar_read(raw) == 2)
  },
  "duckdb, nanoparquet: query-order, COPY" = function() {
    nanoparquet::write_parquet(data.frame(id = 3:1, x = 1:3, y = 0.5), "big.parquet")
    stopifnot(nanoparquet::read_parquet(run(block("query-order", "COPY (SELECT"))$write_query("big.parquet", "out.parquet"))$id == 1:3)
  },
  "mirai: parallelism, random numbers in chunks" = function() {
    code <- c("simulate_one <- function(id, lookup) stats::rnorm(1) + lookup[[id]]", block("parallelism", "simulate_all <- function"), "list(tar_target(lookup, as.list(1:120)), tar_target(sims, simulate_all(seq_along(lookup), lookup)))")
    r <- lapply(c("1", "2"), \(w) { unlink("_targets", recursive = TRUE); with_env("NPROC_INNER", w, build(code)); tar_read(sims) })
    stopifnot(length(r[[1]]) == 120, identical(r[[1]], r[[2]]))
  },
  "mizu: parallelism, pool in a target" = function() {
    code <- c("score_one <- function(id, lookup) id * lookup", block("parallelism", "score_all <- function"), "list(tar_target(s, score_all(1:50 + 0, 2)))")
    r <- lapply(c("1", "2"), \(w) { unlink("_targets", recursive = TRUE); with_env("NPROC_INNER", w, build(code)); tar_read(s) })
    stopifnot(identical(r[[1]], 1:50 * 2), identical(r[[1]], r[[2]]))
  },
  "crew: parallelism, worker count from the environment" = function() {
    code <- c(block("parallelism", "crew_controller_local(workers = nproc"), "list(tar_target(who, Sys.getpid()), tar_target(main, Sys.getenv('MAIN_PID')))")
    with_env("NPROC", "2", build("Sys.setenv(MAIN_PID = Sys.getpid())", code)); stopifnot(tar_read(who) != as.integer(tar_read(main)))
    unlink("_targets", recursive = TRUE); build("Sys.setenv(MAIN_PID = Sys.getpid())", code); stopifnot(tar_read(who) == as.integer(tar_read(main)))
  },
  "crew, autometric: memory, backup controller and memory log" = function() {
    build(block("memory", "crew_options_metrics"), "list(tar_target(a, { Sys.sleep(2.5); 1 }))"); stopifnot(length(list.files("logs", recursive = TRUE)) > 0)
  },
  "nanoparquet, tarchetypes: storage-formats, partial load from the store" = function() {
    build("make_big <- function() data.frame(x1 = 1:3, x2 = 4:6, z = 'a')", as_pipeline(block("storage-formats", "tar_path_target(big, store"))); stopifnot(identical(names(tar_read(two_cols)), c("x1", "x2")))
  },
  "stats: storage-formats, small model object" = function() {
    raw <- data.frame(x1 = stats::rnorm(1e5), x2 = stats::rnorm(1e5)); raw$y <- raw$x1 + stats::rnorm(1e5); fit <- run(block("storage-formats", "fit_model <- function(raw)"), prepare = identity)$fit_model(raw)
    full <- lm(y ~ x1 + x2, raw); stopifnot(all.equal(coef(fit), coef(full)), all.equal(predict(fit, raw[1:5, ]), predict(full, raw[1:5, ])), is.null(fit$model), length(serialize(fit, NULL)) < 0.7 * length(serialize(full, NULL)))
  },
  "ggplot2: storage-formats, plot late" = function() stopifnot(ggplot2::is_ggplot(run(grep("^(plot_means|  ggplot2::ggplot|\\})", block("storage-formats", "plot_means <- function"), value = TRUE)[1:3])$plot_means(data.frame(g = 1:2, y = 1:2)))),
  "utils: diagnose, profile one function" = function() {
    dir.create("R"); writeLines("slow_function <- function(x) {\n  for (i in 1:60) y <- sort(stats::runif(2e5))\n  y\n}", "R/slow.R"); build("tar_source()", "list(tar_target(input, 1:10))")
    old <- options(keep.source = FALSE); on.exit(options(old)); s <- run(block("diagnose", "Rprof(f, "))$s; stopifnot(any(grepl("slow.R#2", rownames(s$by.total), fixed = TRUE)))
  }
)
skipped <- 0
for (what in names(cases)) {
  missing <- Filter(\(p) !requireNamespace(p, quietly = TRUE), strsplit(sub(":.*", "", what), ", ")[[1]])
  if (length(missing)) { message("skipping ", what, ": missing ", paste(missing, collapse = ", ")); skipped <- skipped + 1; next }
  old <- setwd({ d <- tempfile("ref"); dir.create(d); d })
  tryCatch(cases[[what]](), error = \(e) { setwd(old); stop("reference example '", what, "' failed: ", conditionMessage(e), call. = FALSE) }); setwd(old)
}
cat("ok,", length(cases) - skipped, "examples,", skipped, "skipped\n")
