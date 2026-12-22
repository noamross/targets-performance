# Tests for ci_results.R and ci_versions_diff.R against a throwaway git repo.
# Run from bench/: Rscript tests/test_ci.R   (base R; prints "ok" or stops)

rscript <- file.path(R.home("bin"), if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript")
tmp <- tempfile("test-ci-")
dir.create(tmp)
on.exit(unlink(tmp, recursive = TRUE), add = TRUE)
sh <- function(...) {
  status <- system(paste(...), ignore.stdout = TRUE, ignore.stderr = TRUE)
  if (status != 0) stop("failed: ", paste(...))
}
put <- function(path, df) {
  path <- file.path(tmp, "repo", path)
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  utils::write.csv(df, path, row.names = FALSE)
}

# bench-results branch: two runs on three platforms. The second time the first machine is 3 times slower and the last
# one twice as fast. What changes in each topic is written next to it.
labels <- c("linux-x64", "macos-arm64", "windows-x64")
runs <- c("2026-01-01-aaaaaaa", "2026-01-08-bbbbbbb")
dir.create(file.path(tmp, "repo"))
sh("git -C", file.path(tmp, "repo"), "init -q -b bench-results")
times <- function(topic, task, method, s, col = "median_s") {
  stats::setNames(data.frame(topic, task, 100, method, s), c("topic", "task", "n", "method", col))
}
slower <- c(3, 1, 0.5)
for (i in 1:3) {
  library_file <- c("libblas.so.3", "libRblas.dylib", "Rblas.dll")[i]
  put_runs <- function(file, topic, task, method, old, new, col = "median_s") {
    put(file.path("runs", runs[1], labels[i], file), times(topic, task, method, old, col))
    put(file.path("runs", runs[2], labels[i], file), times(topic, task, method, new * slower[i], col))
    put(file.path("latest", labels[i], file), times(topic, task, method, new * slower[i], col))
  }
  # `a` needs twice the time everywhere, `b` half the time on Windows only, p and q swap places by 2%
  put_runs("fastfns/results/t.csv", "fastfns", rep(c("sum", "tie"), c(5, 2)), c("a", "b", "c", "d", "e", "p", "q"),
    c(1, 1.5, 2, 4, 8, 1, 1.02), c(2, if (i == 3) 0.75 else 1.5, 2, 4, 8, 1.02, 1))
  # crossprod() needs 10 times the time everywhere; the method is the file name of the library
  put_runs("blas/results/blas.csv", "blas", c("chol", "crossprod", "qr"), library_file, c(1, 1, 1), c(1, 10, 1))
  # Pipelines have wall_s: the shared object needs 5 times the time everywhere
  put_runs("targets_mech/results/w.csv", "targets_mech", "read", c("shared", "disk", "none"), c(9, 1, 2), c(45, 1, 2), "wall_s")
  # Every method of the topic needs 40 times the time everywhere
  put_runs("remote/results/ordering.csv", "ordering", "filter", c("late", "early"), c(2, 1), c(80, 40))
  # `old` gives no time any more, on Windows `new` neither
  put_runs("vectorize/results/v.csv", "vectorize", c("x", "y", "x", "x"), c("old", "old", "new", "loop"), c(1, 1, 1, 1), c(NA, NA, if (i == 3) NA else 1, 1))
}
# A task with no method name (NA) must not break the fastest-method comparison
put("runs/2026-01-01-aaaaaaa/linux-x64/storage/results/b.csv", times("storage", "write", NA, 1))
put("runs/2026-01-08-bbbbbbb/linux-x64/storage/results/b.csv", times("storage", "write", NA, 1.1))
put(
  "latest/linux-x64/ci/run_log.csv",
  data.frame(
    script = c("fastfns/x.R", "storage/y.R", "storage/z.R"),
    topic = c("fastfns", "storage", "storage"),
    status = c(0, 137, -1),
    killed = c("", "memory", ""),
    reason = c("", "", "needs 99 cores, have 4")
  )
)
# No script was stopped here, so the column `killed` is empty
put("latest/macos-arm64/ci/run_log.csv", data.frame(script = c("fastfns/x.R", "storage/y.R"), topic = c("fastfns", "storage"), status = 0:1, killed = "", reason = ""))
writeBin(
  as.raw(0:255),
  file.path(tmp, "repo/latest/linux-x64/fastfns/results/bin.rds")
)
put("latest/versions.csv", data.frame(package = "x", version = "1"))
put(
  "index.csv",
  data.frame(
    run = rep(runs, each = 3),
    label = labels,
    sha = "s",
    date = "d",
    files = 1
  )
)
sh("git -C", file.path(tmp, "repo"), "add -A")
sh(
  "git -C",
  file.path(tmp, "repo"),
  "-c user.name=t -c user.email=t@t commit -q -m x"
)

out <- file.path(tmp, "out")
res <- system2(
  rscript,
  c(
    "ci_results.R",
    paste0("repo=", file.path(tmp, "repo")),
    "ref=bench-results",
    "fetch=FALSE",
    paste0("out=", out)
  ),
  stdout = TRUE,
  stderr = TRUE
)
if (!is.null(attr(res, "status"))) writeLines(res)
stopifnot(is.null(attr(res, "status")))
stopifnot(file.exists(file.path(out, "linux-x64/fastfns/results/t.csv")))
stopifnot(identical(
  readBin(file.path(out, "linux-x64/fastfns/results/bin.rds"), "raw", 300),
  as.raw(0:255)
))
stopifnot(!file.exists(file.path(out, "versions.csv")))
flags <- utils::read.csv(file.path(out, "flags.csv"), stringsAsFactors = FALSE)
# Speed of the machine and near ties are no change; the number of platforms tells a real change from a runner's
found <- paste(flags$topic, flags$task, flags$detail, paste(flags$platforms, "of", flags$of), sep = " | ")
stopifnot(
  setequal(found[flags$shared], c(
    "storage | storage/y.R | status 137 memory | 1 of 2",
    "storage | storage/y.R | status 1 | 1 of 2",
    "fastfns | sum 100 | a: x2.00 | 3 of 3",
    "fastfns | sum 100 | a -> b (x1.33) | 3 of 3",
    "blas | crossprod 100 | BLAS: x10.00 | 3 of 3",
    "targets_mech | read 100 | shared: x5.00 | 3 of 3",
    "ordering | all tasks | all methods: x40.00 | 3 of 3",
    "vectorize | v.csv | old: no time any more (2 rows) | 3 of 3"
  )),
  flags$kind[1:2] == "failed",
  setequal(flags$labels[1:2], labels[1:2]),
  c("fastfns | sum 100 | b: x0.50 | 1 of 3", "vectorize | v.csv | new: no time any more (1 rows) | 1 of 3") %in% found[!flags$shared],
  flags$labels[flags$detail == "b: x0.50"] == "windows-x64",
  all(flags$detail[!flags$shared & flags$kind != "topic"] %in% c("b: x0.50", "new: no time any more (1 rows)")),
  flags$platforms[!flags$shared] == 1,
  flags$reference[flags$topic == "fastfns"] == "fast-functions",
  any(grepl("a: x2.00", res, fixed = TRUE)),
  !any(grepl("b: x0.50", res, fixed = TRUE)),
  any(grepl(sprintf("8 changes shared by most platforms or failed; %d other changes", sum(!flags$shared)), res, fixed = TRUE)),
  !grepl("NA", found)
)

# From a subdirectory of the repo (the documented "run from bench/" case):
# pathspecs must still resolve from the top level.
sub_dir <- file.path(tmp, "repo", "runs")
out2 <- file.path(tmp, "out2")
res <- system2(rscript, c("ci_results.R", paste0("repo=", sub_dir), "ref=bench-results",
                          "fetch=FALSE", paste0("out=", out2)), stdout = TRUE, stderr = TRUE)
if (!is.null(attr(res, "status"))) writeLines(res)
stopifnot(is.null(attr(res, "status")))
stopifnot(file.exists(file.path(out2, "linux-x64/fastfns/results/t.csv")))

# A git command that fails stops the import, so that old results are not taken for new ones
res <- suppressWarnings(system2(rscript, c("ci_results.R", paste0("repo=", sub_dir), "ref=no-such-branch", "fetch=FALSE",
                                           paste0("out=", out2)), stdout = TRUE, stderr = TRUE))
stopifnot(!is.null(attr(res, "status")), any(grepl("git .* failed", res)))

# ci_versions_diff.R
v <- data.frame(
  package = c("p", "q"),
  version = c("1.0", "2.0"),
  r_version = "4.6.2",
  platform = "x",
  tested = "d"
)
utils::write.csv(v, file.path(tmp, "v1.csv"), row.names = FALSE)
v$version[2] <- "2.1"
utils::write.csv(v, file.path(tmp, "v2.csv"), row.names = FALSE)
diff_out <- function(old, new) {
  gho <- file.path(tmp, "gho")
  unlink(gho)
  system2(
    rscript,
    c("ci_versions_diff.R", old, new),
    stdout = TRUE,
    env = paste0("GITHUB_OUTPUT=", gho)
  )
  readLines(gho)
}
stopifnot(
  diff_out(file.path(tmp, "v1.csv"), file.path(tmp, "v2.csv")) ==
    "changed=true",
  diff_out(file.path(tmp, "v1.csv"), file.path(tmp, "v1.csv")) ==
    "changed=false",
  diff_out(file.path(tmp, "none.csv"), file.path(tmp, "v1.csv")) ==
    "changed=true"
)
# run_suite.R: rows below min_cores / min_ram_gb are skipped (status -1), logged with a reason, not failed
suite <- data.frame(
  script = "fastfns/b6_identity.R", topic = "fastfns", args = "", cap_gb = 1,
  min_cores = 9999, min_ram_gb = NA, est_min = NA, ci = TRUE, needs = "", notes = ""
)
utils::write.csv(suite, file.path(tmp, "suite.csv"), row.names = FALSE)
rlog <- file.path(tmp, "rlog.csv")
res <- system2(
  rscript,
  c("run_suite.R", paste0("suite=", file.path(tmp, "suite.csv")), paste0("log=", rlog)),
  stdout = TRUE,
  stderr = TRUE
)
stopifnot(is.null(attr(res, "status")), any(grepl("1 skipped", res)))
lg <- utils::read.csv(rlog, stringsAsFactors = FALSE)
stopifnot(lg$status == -1, grepl("cores", lg$reason))
cat("ok\n")

# A new commit of a GitHub-installed package counts as a change
v$remote_sha <- c("", "abc1234")
utils::write.csv(v, file.path(tmp, "v3.csv"), row.names = FALSE)
v$remote_sha[2] <- "def5678"
utils::write.csv(v, file.path(tmp, "v4.csv"), row.names = FALSE)
stopifnot(
  diff_out(file.path(tmp, "v3.csv"), file.path(tmp, "v3.csv")) == "changed=false",
  diff_out(file.path(tmp, "v3.csv"), file.path(tmp, "v4.csv")) == "changed=true",
  diff_out(file.path(tmp, "v2.csv"), file.path(tmp, "v3.csv")) == "changed=true"
)
cat("ok versions sha\n")
