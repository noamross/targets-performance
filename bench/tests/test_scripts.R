# Runs every script the skill ships on a small pipeline built with the installed packages, the way a user
# would. Run it after upgrading targets or changing a script: no benchmark notices when a script breaks.
# From bench/: Rscript tests/test_scripts.R   (needs targets, tarchetypes and qs2; prints "ok" or stops)
source("_common.R")
Sys.unsetenv("TAR_ASK") # _common.R sets it, a user's session does not have it

# Cases that fail with the scripts as they are. The test says so when one of them starts to work.
known_broken <- c(
  "tar_profile.R measure= on a tar_format() target", "tar_snapshot.R on a tar_format() target",
  "tar_profile.R with _targets.yaml", "tar_dag.R with _targets.yaml", "startup_cost.R with _targets.yaml",
  "profile_pipeline.R with _targets.yaml", "tar_snapshot.R with _targets.yaml")

scripts <- normalizePath("../skills/targets-performance/scripts")
Sys.setenv(R_LIBS = paste(normalizePath(.libPaths()), collapse = .Platform$path.sep))

# The same pipeline twice: with the default file names, and with other names set in _targets.yaml
pipeline <- c(
  "library(targets)",
  "custom <- tar_format(read = function(path) qs2::qs_read(path),",
  "  write = function(object, path) qs2::qs_save(object, path))",
  "slow <- function(x) { t <- proc.time()[[1]]; while (proc.time()[[1]] - t < 0.2) sum(runif(1e4)); x }",
  "list(",
  "  tar_target(file, 'in.txt', format = 'file'),",
  "  tar_target(table, data.frame(g = rep(1:3, 50000), x = runif(150000)), format = 'qs'),",
  "  tar_target(by_format, slow(table$x), format = custom),",
  "  tar_target(keys, 1:3),",
  "  tar_target(part, slow(sum(table$x[table$g == keys])), pattern = map(keys)),",
  "  tarchetypes::tar_map(list(p = c(0.1, 0.9)), tar_target(q, quantile(table$x, p))),",
  "  tar_target(model, lm(x ~ g, table)),",
  "  tar_target(total, sum(by_format) + sum(part) + coef(model)[[1]] + nchar(file)))")
make_project <- function(script, yaml = NULL) {
  dir <- tempfile("scripts-"); dir.create(dir)
  writeLines(pipeline, file.path(dir, script)); writeLines("a", file.path(dir, "in.txt"))
  if (length(yaml)) writeLines(yaml, file.path(dir, "_targets.yaml"))
  run <- processx::run(rscript_bin(), c("-e", "targets::tar_make(reporter = 'silent')"), wd = dir, error_on_status = FALSE)
  if (run$status) stop("the test pipeline did not build:\n", run$stderr, call. = FALSE)
  dir
}
plain <- make_project("_targets.R")
yaml <- make_project("pipeline.R", c("main:", "  script: pipeline.R", "  store: store"))
profiles <- tempfile("profile-"); snapshot <- tempfile("snapshot-")

call <- function(dir, script, ...) {
  run <- processx::run(rscript_bin(), c(file.path(scripts, script), ...), wd = dir, error_on_status = FALSE, stderr_to_stdout = TRUE)
  list(ok = run$status == 0, out = run$stdout)
}
save_and_compare <- function(dir, ...) {
  unlink(snapshot, recursive = TRUE)
  saved <- call(dir, "tar_snapshot.R", "save", snapshot, ...)
  compared <- call(dir, "tar_snapshot.R", "compare", snapshot, ...)
  list(ok = saved$ok && compared$ok && !grepl("DIFFERS|MISSING", compared$out), out = paste0(saved$out, compared$out))
}
case <- function(run, text) list(run = run, text = text) # `text` must appear in the output
cases <- list(
  "check_versions.R" = case(\() call(plain, "check_versions.R"), "skill tested"),
  "machine_profile.R" = case(\() call(plain, "machine_profile.R"), "cores"),
  "tar_profile.R" = case(\() call(plain, "tar_profile.R"), "by_format"),
  "tar_profile.R measure=" = case(\() call(plain, "tar_profile.R", "measure=table"), "table"),
  "tar_profile.R measure= on a tar_format() target" = case(\() call(plain, "tar_profile.R", "measure=by_format"), "by_format"),
  "tar_profile.R with _targets.yaml" = case(\() call(yaml, "tar_profile.R"), "by_format"),
  "tar_dag.R" = case(\() call(plain, "tar_dag.R", "workers=2,4"), "critical path"),
  "tar_dag.R outdated=TRUE" = case(\() call(plain, "tar_dag.R", "outdated=TRUE"), "nothing to build"),
  "tar_dag.R with _targets.yaml" = case(\() call(yaml, "tar_dag.R"), "critical path"),
  "tar_snapshot.R" = case(\() save_and_compare(plain, "table", "model", "total"), "total"),
  "tar_snapshot.R on a tar_format() target" = case(\() save_and_compare(plain, "by_format"), "by_format"),
  "tar_snapshot.R with _targets.yaml" = case(\() save_and_compare(yaml, "total"), "total"),
  "startup_cost.R" = case(\() call(plain, "startup_cost.R", "reps=1"), "targets"),
  "startup_cost.R with _targets.yaml" = case(\() call(yaml, "startup_cost.R", "reps=1"), "targets"),
  "profile_pipeline.R" = case(\() call(plain, "profile_pipeline.R", paste0("out=", profiles), "names=by_format"), "by_format"),
  "profile_pipeline.R with _targets.yaml" = case(\() call(yaml, "profile_pipeline.R", paste0("out=", profiles, "-yaml"), "names=by_format"), "by_format"),
  "profile_summary.R" = case(\() call(plain, "profile_summary.R", file.path(profiles, "profiles")), "by_format"),
  "formats.R" = case(\() {
    run <- processx::run(rscript_bin(), c("-e", "library(targets); source(commandArgs(TRUE)[1]); cat('sourced')", file.path(scripts, "formats.R")), error_on_status = FALSE, stderr_to_stdout = TRUE)
    list(ok = run$status == 0, out = run$stdout)
  }, "sourced"))
untested <- setdiff(list.files(scripts, "\\.R$"), sub("\\.R.*", ".R", names(cases)))
if (length(untested)) stop("no case for ", toString(untested), call. = FALSE)
stopifnot(known_broken %in% names(cases))

broken <- character()
for (name in names(cases)) {
  result <- cases[[name]]$run()
  works <- result$ok && grepl(cases[[name]]$text, result$out, fixed = TRUE)
  if (!works) broken <- c(broken, name)
  cat(sprintf("%-50s %s\n", name, if (works) "ok" else if (name %in% known_broken) "fails (known)" else "FAILS"))
  if (!works && !name %in% known_broken) cat(paste0("    ", utils::tail(strsplit(result$out, "\n")[[1]], 8), "\n"), sep = "")
}
unlink(c(plain, yaml, snapshot, profiles, paste0(profiles, "-yaml")), recursive = TRUE)
fixed <- setdiff(known_broken, broken)
if (length(fixed)) cat("Works now, take it out of `known_broken`: ", paste(fixed, collapse = "; "), "\n", sep = "")
if (length(new <- setdiff(broken, known_broken)))
  stop("broken with targets ", utils::packageVersion("targets"), ": ", paste(new, collapse = "; "), call. = FALSE)
cat("ok\n")
