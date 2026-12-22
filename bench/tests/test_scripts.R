# Runs every script the skill ships on a small pipeline built with the installed packages, the way a user
# would. Run it after upgrading targets or changing a script: no benchmark notices when a script breaks.
# From bench/: Rscript tests/test_scripts.R   (needs targets, tarchetypes, qs2, ggplot2, purrr and curl; prints "ok" or stops)
source("_common.R")
Sys.unsetenv("TAR_ASK") # _common.R sets it, a user's session does not have it

# Cases that fail with the scripts as they are. The test says so when one of them starts to work.
known_broken <- character()

# A copy in a folder with a space in its name, which Rscript passes on in a form of its own
skill <- tempfile("a skill-"); dir.create(skill)
stopifnot(file.copy(c("../skills/targets-performance/scripts", Sys.glob("../skills/targets-performance/*.csv")), skill, recursive = TRUE))
scripts <- file.path(normalizePath(skill), "scripts")
Sys.setenv(R_LIBS = paste(normalizePath(.libPaths()), collapse = .Platform$path.sep))

# The same pipeline twice: with the default file names, and with other names set in _targets.yaml. `sent` and
# `stored` would write outside the store if SEND were set, which it never is.
pipeline <- c(
  "library(targets)",
  "custom <- tar_format(read = function(path) qs2::qs_read(path),",
  "  write = function(object, path) qs2::qs_save(object, path))",
  "slow <- function(x) { t <- proc.time()[[1]]; while (proc.time()[[1]] - t < 0.2) sum(runif(1e4)); x }",
  "sending <- function() Sys.getenv('SEND') == 'yes'",
  "notify <- function(x) { if (sending()) curl::curl_upload('in.txt', 'https://example.org'); x }",
  "list(",
  "  tar_target(file, 'in.txt', format = 'file'),",
  "  tar_target(table, data.frame(g = rep(1:3, 100000), x = runif(300000), y = 1:300000, z = 'a'), format = 'qs'),",
  "  tar_target(by_format, slow(table$x), format = custom),",
  "  tar_target(keys, unique(table$g)),",
  "  tar_target(part, slow(sum(table$x[table$g == keys])), pattern = map(keys)),",
  "  tar_target(first_g, subset(table, g == 1, c(g, x))),",
  "  tar_target(rows, slow(nrow(first_g))),",
  "  tar_target(changed, transform(table[1:2000, ], x = x * 100)),", # has the column names of `table`, not its values
  "  tar_target(dropped, vapply(subset(table, select = -z), function(v) length(unique(v)), 0L)),",
  "  tarchetypes::tar_map(list(p = c(0.1, 0.9)), tar_target(q, quantile(table$x, p))),",
  "  tar_target(model, lm(x ~ g, table)),",
  "  tar_target(total, slow(sum(by_format) + sum(part) + coef(model)[[1]] + nchar(file))),",
  "  tar_target(sent, slow(slow(notify(total)))),",
  "  tar_target(stored, { if (sending()) DBI::dbExecute(con, 'DROP TABLE t'); slow(slow(total)) }),",
  "  tar_target(asked, { if (sending()) DBI::dbExecute(con, 'SET threads = 1'); slow(total) }))")
# What goes wrong in real pipelines: a target that fails and one that therefore never ran, values and files kept outside
# the store, a plot, a folder as a file target, branches of branches, and uploads that do not look like one
trouble <- c(
  "library(targets)",
  "tar_option_set(error = 'continue')",
  "wait <- function(x, s = 0.1) { t <- proc.time()[[1]]; while (proc.time()[[1]] - t < s) sum(runif(1e4)); x }",
  "sending <- function() Sys.getenv('SEND') == 'yes'",
  "keep_trying <- purrr::possibly(curl::curl_upload, NULL)",
  "send_there <- purrr::partial(curl::curl_upload, url = 'https://example.org')",
  "try_reading <- purrr::possibly(utils::read.csv, NULL)",
  "tools <- list(push = function(f) curl::curl_upload(f, 'https://example.org'))",
  "list(",
  "  tar_target(fine, wait(1)),",
  "  tar_target(fails, stop('planned')),",
  "  tar_target(after, fails + 1),",
  "  tar_target(plot, ggplot2::ggplot(mtcars, ggplot2::aes(wt, mpg)) + ggplot2::geom_point()),",
  "  tar_target(folder, { dir.create('parts', showWarnings = FALSE); writeLines('a', 'parts/a.txt'); 'parts' }, format = 'file'),",
  "  tar_target(kept, wait(2), repository = tar_repository_cas_local('cas')),",
  "  tar_target(never, wait(3), cue = tar_cue('never')),",
  "  tar_target(own_file, { if (sending()) write.csv(mtcars, 'table.csv'); wait(4) }),",
  "  tar_target(tried, { if (sending()) keep_trying('in.txt', 'https://example.org'); wait(5) }),",
  "  tar_target(part_of, { if (sending()) send_there('in.txt'); wait(5) }),",
  "  tar_target(by_name, { if (sending()) lapply('in.txt', curl_upload, url = 'https://example.org'); wait(6) }, packages = 'curl'),",
  "  tar_target(by_text, { if (sending()) do.call('curl_upload', list('in.txt')); wait(7) }, packages = 'curl'),",
  "  tar_target(in_list, { if (sending()) tools$push('in.txt'); wait(8) }),",
  "  tar_target(by_verb, { if (sending()) curl::handle_setopt(curl::new_handle(), customrequest = 'PUT'); wait(9) }),",
  "  tar_target(by_sql, { if (sending()) DBI::dbGetQuery(con, 'WITH n AS (SELECT 1) INSERT INTO t SELECT * FROM n'); wait(10) }),",
  "  tar_target(settings, { if (sending()) DBI::dbExecute(con, 'LOAD httpfs; SET threads = 1;'); wait(11) }),",
  "  tar_target(reads_only, { if (sending()) try_reading('x.csv'); wait(data.frame(zip = 1, upload = 2)$upload) }),",
  "  tar_target(paths, c('one.txt', 'two.txt')),",
  "  tar_target(files, paths, pattern = map(paths), format = 'file'),",
  "  tar_target(first, wait(readLines(files), if (files == 'one.txt') 0.1 else 0.8), pattern = map(files)),",
  "  tar_target(second, wait(first, if (first == 'one') 0.8 else 0.1), pattern = map(first)),",
  "  tar_target(k, 1:3),",
  "  tar_target(whole, length(first) + k, pattern = map(k)),",
  "  tar_target(wide, data.frame(k = rep(1:2, 1e5), v = runif(2e5))),",
  "  tar_target(by_k, sum(wide$v[wide$k == k]), pattern = map(k)))")
make_project <- function(script, yaml = NULL, code = pipeline) {
  dir <- tempfile("scripts-"); dir.create(dir)
  writeLines(code, file.path(dir, script)); writeLines("a", file.path(dir, "in.txt"))
  writeLines("one", file.path(dir, "one.txt")); writeLines("two", file.path(dir, "two.txt"))
  if (length(yaml)) writeLines(yaml, file.path(dir, "_targets.yaml"))
  run <- processx::run(rscript_bin(), c("-e", "targets::tar_make(reporter = 'silent')"), wd = dir, error_on_status = FALSE)
  if (run$status) stop("the test pipeline did not build:\n", run$stderr, call. = FALSE)
  dir
}
plain <- make_project("_targets.R")
yaml <- make_project("pipeline.R", c("main:", "  script: pipeline.R", "  store: store"))
troubled <- make_project("_targets.R", code = trouble)
# One target that was never built
writeLines(sub("tar_target(k, 1:3)", "tar_target(k, 1:3), tar_target(added, fine + 1)", trouble, fixed = TRUE), file.path(troubled, "_targets.R"))
flat <- make_project("_targets.R", code = "library(targets); list(tar_target(a, 1), tar_target(b, 2))") # nothing depends on anything
unbuilt <- tempfile("scripts-"); dir.create(unbuilt); writeLines("library(targets); list(tar_target(a, 1))", file.path(unbuilt, "_targets.R"))
other <- tempfile("other-"); dir.create(file.path(other, "store"), recursive = TRUE); writeLines("mine", file.path(other, "store", "data.txt"))
md5 <- function(dir) tools::md5sum(list.files(dir, all.files = TRUE, recursive = TRUE, full.names = TRUE))
profiles <- tempfile("profile-"); snapshot <- tempfile("snapshot-")
names_of <- function(dir) sub("(_[0-9a-f]{16})?\\.Rprof$", "", list.files(file.path(dir, "profiles")))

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
# All of `text` must appear in the output. `fails` = the script must stop.
case <- function(run, text, fails = FALSE) list(run = run, text = text, fails = fails)
# Value in `column` of the last printed table that has a row starting with `row`; the columns up to it hold no spaces
cell <- function(out, row, column) {
  words <- strsplit(trimws(strsplit(out, "\n")[[1]]), " +")
  at <- max(which(vapply(words, \(w) length(w) && w[1] == row, NA)))
  header <- max(which(vapply(words[seq_len(at)], \(w) column %in% w, NA)))
  as.numeric(words[[at]][match(column, words[[header]])])
}
expect <- function(result, ok) { result$ok <- result$ok && isTRUE(ok(result$out)); result }
# Runs the script and checks that it changed no file of the project
untouched <- function(dir, ...) { before <- md5(dir); result <- call(dir, ...); result$ok <- result$ok && identical(before, md5(dir)); result }
# The snapshot of the troubled project, after a change by hand
compare_after <- function(change) { change(); call(troubled, "tar_snapshot.R", "compare", snapshot, "trust=TRUE") }
# A pipeline built one target at a time spends time outside its commands, and one worker needs the sum of all.
cases <- list(
  "check_versions.R" = case(\() call(plain, "check_versions.R"), "skill tested"),
  "machine_profile.R" = case(\() expect(call(plain, "machine_profile.R"), \(out) !nzchar(Sys.getenv("CI")) || !grepl("check path", out)), c("cores", "BLAS")), # the script knows the BLAS of every CI platform
  "tar_profile.R" = case(\() expect(call(plain, "tar_profile.R", "measure=none"), \(out)
    # `keys` has three values but is one reader; `part` reads the table in each of its three branches
    cell(out, "table", "downstream") == 9 && cell(out, "table", "loads") == 11), c("by_format", "one at a time", "s outside them")),
  "tar_profile.R script=none" = case(\() call(plain, "tar_profile.R", "script=none"), c("by_format", "no graph")),
  "tar_profile.R measure=" = case(\() call(plain, "tar_profile.R", "measure=table"), c("table: ", "MB in memory", "11 loads")),
  "tar_profile.R measure= on a tar_format() target" = case(\() call(plain, "tar_profile.R", "measure=by_format"), "add trust=TRUE"),
  "tar_profile.R measure= trust=TRUE" = case(\() call(plain, "tar_profile.R", "measure=by_format", "trust=TRUE"), c("by_format: ", "s per read")),
  "tar_profile.R with _targets.yaml" = case(\() call(yaml, "tar_profile.R"), "by_format"),
  "tar_dag.R" = case(\() expect(call(plain, "tar_dag.R", "workers=2,4"), \(out)
    cell(out, "2", "speedup") > 1.1 && cell(out, "4", "speedup") > cell(out, "2", "speedup")),
    c("critical path", "s outside commands", "the main process loads table", "3 branches of part")),
  "tar_dag.R outdated=TRUE" = case(\() call(plain, "tar_dag.R", "outdated=TRUE"), "nothing to build"),
  "tar_dag.R with _targets.yaml" = case(\() call(yaml, "tar_dag.R"), "critical path"),
  "tar_partial.R" = case(\() expect(call(plain, "tar_partial.R", "min_mb=1", "trust=TRUE"), \(out)
    cell(out, "part", "loads") == 3 && cell(out, "part", "pct_of_object") < 70 && !grepl("changed <- table", out) && grepl("dropped +1 +[?]", out)),
    c("1/4", "2/4", "g == keys", "first_g <- table: 2 of 4 columns", "sends it to the worker for: part")),
  "tar_partial.R names= with _targets.yaml" = case(\() call(yaml, "tar_partial.R", "names=table"), "9 readers"),
  "tar_blast.R" = case(\() expect(call(plain, "tar_blast.R"), \(out)
    cell(out, "slow", "targets_rerun") == 7 && cell(out, "notify", "targets_rerun") == 1 && cell(out, "sending", "direct") == 3), "An edit reruns"),
  "tar_blast.R with _targets.yaml" = case(\() call(yaml, "tar_blast.R"), "An edit reruns"),
  "tar_snapshot.R" = case(\() save_and_compare(plain, "table", "model", "total"), "total"),
  "tar_snapshot.R on a tar_format() target" = case(\() call(plain, "tar_snapshot.R", "save", tempfile("none-"), "by_format"), "add trust=TRUE", fails = TRUE),
  "tar_snapshot.R trust=TRUE" = case(\() save_and_compare(plain, "trust=TRUE", "by_format"), "by_format"),
  "tar_snapshot.R with _targets.yaml" = case(\() save_and_compare(yaml, "total"), "total"),
  "tar_snapshot.R with failed targets, a plot and a folder" = case(\() save_and_compare(troubled, "trust=TRUE"), c("no stored value: fails, after", "plot: ", "folder: IDENTICAL")),
  "tar_snapshot.R compare without trust=TRUE" = case(\() expect(call(troubled, "tar_snapshot.R", "compare", snapshot), \(out) FALSE), "add trust=TRUE", fails = TRUE),
  "tar_snapshot.R sees a changed file in a folder" = case(\() compare_after(\() writeLines("b", file.path(troubled, "parts", "a.txt"))), c("parts/a.txt", "fine: IDENTICAL"), fails = TRUE),
  "tar_snapshot.R sees a changed value" = case(\() compare_after(\() { writeLines("a", file.path(troubled, "parts", "a.txt")); qs2::qs_save(2, file.path(snapshot, "fine.qs2")) }), c("fine: DIFFERS", "folder: IDENTICAL"), fails = TRUE),
  "tar_snapshot.R sees a changed plot" = case(\() compare_after(\() { p <- qs2::qs_read(file.path(snapshot, "plot.qs2")); p$data$mpg[1] <- 0; qs2::qs_save(p, file.path(snapshot, "plot.qs2")) }), "plot: DIFFERS", fails = TRUE),
  "tar_snapshot.R without a folder" = case(\() call(plain, "tar_snapshot.R", "save", "store=_targets"), "usage", fails = TRUE),
  "tar_dag.R with failed targets and branches of branches" = case(\() expect(call(troubled, "tar_dag.R", "workers=2"), \(out)
    # second[i] waits for first[i] only: 0.9 s, not 1.6 s
    as.numeric(sub(".*in parallel: critical path ([0-9.]+) s.*", "\\1", out)) < 1.3), c("no previous build time (counted as 0 s): added", "had failed")),
  "tar_profile.R with failed targets" = case(\() expect(call(troubled, "tar_profile.R", "measure=none"), \(out)
    # each branch of `first` is read by one branch of `second` and by all three of `whole`
    all(grepl(" 2 +4 ", grep("^ *first_[0-9a-f]+ .* 0[.]", strsplit(out, "\n")[[1]], value = TRUE)[1]))), "cannot be read from the time stamps"),
  "tar_partial.R and a table that only branches read" = case(\() call(troubled, "tar_partial.R", "min_mb=1"), c("wide: ", "1 readers, 3 loads")),
  "tar_dag.R, targets that do not depend on each other" = case(\() call(flat, "tar_dag.R"), "predicted wall time"),
  "tar_partial.R, targets that do not depend on each other" = case(\() call(flat, "tar_partial.R"), "no target of at least"),
  "tar_dag.R before the first build" = case(\() call(unbuilt, "tar_dag.R"), "nothing has been built", fails = TRUE),
  "tar_partial.R before the first build" = case(\() call(unbuilt, "tar_partial.R"), "nothing has been built", fails = TRUE),
  "tar_dag.R stops at a wrong option" = case(\() call(plain, "tar_dag.R", "worker=3"), "worker=3", fails = TRUE),
  "tar_profile.R stops at a wrong option" = case(\() call(plain, "tar_profile.R", "Store=other"), "Store=other", fails = TRUE),
  "startup_cost.R" = case(\() call(plain, "startup_cost.R", "reps=1"), "targets"),
  "startup_cost.R with _targets.yaml" = case(\() call(yaml, "startup_cost.R", "reps=1"), "targets"),
  # targets that may write outside the store are left out, a harmless setting is not
  "profile_pipeline.R only lists at first" = case(\() expect(call(plain, "profile_pipeline.R", paste0("out=", profiles), "top=5"), \(out) !dir.exists(profiles)), c("no target has run", "run=TRUE")),
  "profile_pipeline.R" = case(\() expect(untouched(plain, "profile_pipeline.R", paste0("out=", profiles), "top=5", "run=TRUE"), \(out)
    setequal(names_of(profiles), c("part", "by_format", "rows", "total", "asked"))), c("sent: curl_upload", "stored: dbExecute, SQL that writes")),
  "profile_pipeline.R with _targets.yaml" = case(\() expect(untouched(yaml, "profile_pipeline.R", paste0("out=", profiles, "-yaml"), "names=sent", "run=TRUE"), \(out)
    identical(names_of(paste0(profiles, "-yaml")), "sent")), "will run because names= has them"),
  "profile_pipeline.R, writes in disguise" = case(\() expect(untouched(troubled, "profile_pipeline.R", paste0("out=", profiles, "-2"), "top=50", "run=TRUE"), \(out) {
    ran <- names_of(paste0(profiles, "-2")); left_out <- c("kept", "own_file", "tried", "part_of", "by_name", "by_text", "in_list", "by_verb", "by_sql", "folder", "files")
    all(c("fine", "never", "settings", "reads_only", "first", "second") %in% ran) && !any(left_out %in% ran)
  }), c("own_file: write.csv", "tried: curl_upload", "part_of: curl_upload", "by_name: curl_upload", "by_text: curl_upload", "in_list: push, curl_upload", "by_verb: PUT", "by_sql: SQL that writes", "outside the store of the project: kept")),
  "profile_pipeline.R removes old profiles" = case(\() expect(call(troubled, "profile_pipeline.R", paste0("out=", profiles, "-2"), "names=fine", "run=TRUE"), \(out)
    identical(names_of(paste0(profiles, "-2")), "fine")), "profiling 1 target"),
  "profile_pipeline.R leaves a folder of others alone" = case(\() expect(call(plain, "profile_pipeline.R", paste0("out=", other), "names=rows", "run=TRUE"), \(out) FALSE), "is not empty", fails = TRUE),
  "nothing was deleted there" = case(\() list(ok = file.exists(file.path(other, "store", "data.txt")), out = ""), ""),
  "profile_pipeline.R refuses a folder in the project" = case(\() call(plain, "profile_pipeline.R", "out=new/folder"), "must be outside", fails = TRUE),
  "profile_pipeline.R refuses a folder that exists in the project" = case(\() call(plain, "profile_pipeline.R", "out=_targets/meta"), "must be outside", fails = TRUE),
  "profile_summary.R" = case(\() call(plain, "profile_summary.R", file.path(profiles, "profiles")), "by_format"),
  "formats.R" = case(\() {
    run <- processx::run(rscript_bin(), c("-e", "library(targets); source(commandArgs(TRUE)[1]); cat('sourced')", file.path(scripts, "formats.R")), error_on_status = FALSE, stderr_to_stdout = TRUE)
    list(ok = run$status == 0, out = run$stdout)
  }, "sourced"))
# Last, because it changes the project. With one of two files changed, these run again: one branch each of files, first and
# second, the three of whole, the targets that failed or were never built, and in_list (a list that holds a function
# counts as changed after any edit of its file)
cases[["tar_dag.R outdated=TRUE counts branches"]] <- case(\() { writeLines("two!", file.path(troubled, "two.txt")); call(troubled, "tar_dag.R", "outdated=TRUE") }, "outdated targets only; 10 tasks")
untested <- setdiff(list.files(scripts, "^[^_].*\\.R$"), sub("\\.R.*", ".R", names(cases))) # _common.R holds helpers
if (length(untested)) stop("no case for ", toString(untested), call. = FALSE)
stopifnot(known_broken %in% names(cases))

broken <- character()
for (name in names(cases)) {
  result <- cases[[name]]$run()
  works <- result$ok != cases[[name]]$fails && all(vapply(cases[[name]]$text, grepl, NA, x = result$out, fixed = TRUE))
  if (!works) broken <- c(broken, name)
  cat(sprintf("%-50s %s\n", name, if (works) "ok" else if (name %in% known_broken) "fails (known)" else "FAILS"))
  if (!works && !name %in% known_broken) cat(paste0("    ", utils::tail(strsplit(result$out, "\n")[[1]], 8), "\n"), sep = "")
}
unlink(c(skill, plain, yaml, troubled, flat, unbuilt, other, snapshot, profiles, paste0(profiles, c("-yaml", "-2"))), recursive = TRUE)
fixed <- setdiff(known_broken, broken)
if (length(fixed)) cat("Works now, take it out of `known_broken`: ", paste(fixed, collapse = "; "), "\n", sep = "")
if (length(new <- setdiff(broken, known_broken)))
  stop("broken with targets ", utils::packageVersion("targets"), ": ", paste(new, collapse = "; "), call. = FALSE)
cat("ok\n")
