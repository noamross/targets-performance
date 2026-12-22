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
# one twice as fast. `a` needs twice the time everywhere, `b` half the time on Windows only, p and q swap places by 2%.
labels <- c("linux-x64", "macos-arm64", "windows-x64")
runs <- c("2026-01-01-aaaaaaa", "2026-01-08-bbbbbbb")
dir.create(file.path(tmp, "repo"))
sh("git -C", file.path(tmp, "repo"), "init -q -b bench-results")
timing <- function(a, b, p, q) {
  data.frame(
    topic = "fastfns",
    task = rep(c("sum", "tie"), c(5, 2)),
    n = 100,
    method = c("a", "b", "c", "d", "e", "p", "q"),
    median_s = c(a, b, 2, 4, 8, p, q)
  )
}
slower <- c(3, 1, 0.5)
for (i in 1:3) {
  old <- timing(1, 1.5, 1, 1.02)
  new <- timing(2, if (i == 3) 0.75 else 1.5, 1.02, 1)
  new$median_s <- new$median_s * slower[i]
  put(file.path("runs", runs[1], labels[i], "fastfns/results/t.csv"), old)
  put(file.path("runs", runs[2], labels[i], "fastfns/results/t.csv"), new)
  put(file.path("latest", labels[i], "fastfns/results/t.csv"), new)
}
# A task with no method name (NA) must not break the fastest-method comparison
no_method <- function(s) {
  data.frame(topic = "blas", task = "chol", n = 1, method = NA, median_s = s)
}
put("runs/2026-01-01-aaaaaaa/linux-x64/blas/results/b.csv", no_method(1))
put("runs/2026-01-08-bbbbbbb/linux-x64/blas/results/b.csv", no_method(1.1))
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
stopifnot(
  identical(flags$kind, c("failed", "fastest", "median", "median")),
  identical(flags$detail, c("status 137 memory", "a -> b (x1.33)", "a: x2.00", "b: x0.50")),
  identical(flags$platforms, c(1L, 3L, 3L, 1L)),
  flags$of == 3,
  identical(flags$shared, c(TRUE, TRUE, TRUE, FALSE)),
  flags$labels[1] == "linux-x64",
  flags$labels[4] == "windows-x64",
  flags$reference == c("storage-formats", rep("fast-functions", 3)),
  any(grepl("a: x2.00", res, fixed = TRUE)),
  !any(grepl("b: x0.50", res, fixed = TRUE)),
  any(grepl("1 other change", res, fixed = TRUE))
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
