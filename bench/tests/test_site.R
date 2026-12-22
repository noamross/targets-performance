# The site describes every topic and results file that CI produces, and its menus lead to pages that exist.
# Run from bench/: Rscript tests/test_site.R   (base R; prints "ok" or stops; does not render the site)
topics <- utils::read.csv("site/topics.csv"); files <- utils::read.csv("site/files.csv"); guides <- utils::read.csv("site/guides.csv"); swaps <- utils::read.csv("site/swaps.csv")
fail <- function(...) stop(..., call. = FALSE)
need <- function(what, x) if (length(x)) fail(what, ": ", paste(x, collapse = ", "))
yml <- readLines("site/_quarto.yml"); nav <- sub(".*href: *([^ ]+\\.qmd).*", "\\1", grep("href: .*\\.qmd", yml, value = TRUE))
need("menu entries without a page", nav[!file.exists(file.path("site", nav))])
need("pages without a menu entry", setdiff(grep("^_", basename(Sys.glob("site/*.qmd")), value = TRUE, invert = TRUE), nav))
need("topics without a page", topics$dir[!file.exists(sprintf("site/%s.qmd", topics$dir))])
need("guides without a page", guides$file[!file.exists(sprintf("site/%s.qmd", guides$file))])
need("guide pages missing from guides.csv", setdiff(sub("\\.qmd$", "", basename(Sys.glob("site/guide-*.qmd"))), guides$file))
need("guide links in files.csv to pages that do not exist", setdiff(grep("^guide-", files$reference, value = TRUE), guides$file))

# Results with a time per method, written by scripts that run in CI (one copy per platform in ci-results or committed)
timed <- function(f) { n <- names(utils::read.csv(f, nrows = 1)); all(c("topic", "task", "n", "method") %in% n) && any(c("median_s", "wall_s") %in% n) }
made <- unique(c(sub("^ci-results/[^/]+/", "", Sys.glob("ci-results/*/*/results/*.csv")), Sys.glob(file.path(c("models", "textfiles"), "results/*.csv"))))
made <- made[vapply(made, \(f) timed(if (file.exists(f)) f else Sys.glob(file.path("ci-results/*", f))[1]), NA)]
need("results files without a description in site/files.csv", setdiff(made, files$file))
need("topics without a row in site/topics.csv", setdiff(sub("/.*", "", made), topics$dir))

# Rows that the guides ask for by name exist in the committed results
for (i in seq_len(nrow(swaps))) {
  d <- utils::read.csv(swaps$file[i]); m <- d$method[d$task == swaps$task[i]]
  need(paste("swaps.csv row", i, "asks for methods that do not exist"), setdiff(c(swaps$slow[i], swaps$fast[i]), m))
}

# How far platforms agree, on made-up seconds for three platforms: x wins t1 everywhere; x wins t2 overall but loses on C;
# in t4 only the number of threads changes places; t3 ran on one platform and the pipeline benchmark does not count
p <- new.env(); sys.source("platform_results.R", p)
seconds <- function(task, method, s, dir = "t") data.frame(label = LETTERS[seq_along(s)], task, n = 1, method, seconds = s, file = paste0(dir, "/results/a.csv"), dir)
d <- rbind(seconds("t1", "x", c(1, 1, 1)), seconds("t1", "y", c(2, 3, 2)), seconds("t1", "z", c(4, 4, 8)), seconds("t2", "x", c(1, 1, 3)), seconds("t2", "y", c(2, 1.2, 1)),
  seconds("t3", "x", 5), seconds("t3", "y", 1), seconds("t4", "f, 2 threads", c(1, 1, 4)), seconds("t4", "f, 4 threads", c(2, 2, 1)), seconds("t5", "x", c(1, 9, 1), "targets_mech"), seconds("t5", "y", c(2, 1, 2), "targets_mech"))
a <- p$platform_agreement(d); ex <- p$platform_exceptions(a); pairs <- p$platform_pairs(a)
stopifnot(all.equal(as.vector(a$worst), c(1, 3, 4)), nrow(ex) == 1, ex$label == "C", ex$ratio == 3, ex$overall == "x", ex$best_there == "y",
  all.equal(sort(pairs$med), c(1.2, 2, 2, 2, 4)), sum(pairs$same) == 3, !pairs$same[which.min(pairs$med)])

# Helpers of the guides, on results of two made-up platforms: methods stopped at the memory cap on one or both, one with a different result
if (requireNamespace("ggplot2", quietly = TRUE)) {
  br <- tempfile("results-"); row <- function(method, wall_s, same = TRUE) data.frame(topic = "t", task = "job", n = 1, method, wall_s, peak_rss_mb = 1000, identical_to_ref = same, notes = if (is.na(wall_s)) "KILLED at memory cap" else "")
  for (l in c("linux-x64", "macos-arm64")) {
    d <- rbind(row("usual", 10), row("quick", 5), row("wrong", 1, same = FALSE), row("big", if (l == "linux-x64") NA else 2), row("huge", NA), if (l != "linux-x64") row("elsewhere", 1))
    dir.create(file.path(br, "latest", l, "t", "results"), recursive = TRUE); utils::write.csv(d, file.path(br, "latest", l, "t", "results", "a.csv"), row.names = FALSE)
  }
  utils::write.csv(data.frame(label = c("linux-x64", "macos-arm64"), scope = "full", run = 1:2, date = "2000-01-01", sha = "0000000"), file.path(br, "index.csv"), row.names = FALSE)
  Sys.setenv(BENCH_RESULTS = br); h <- new.env(); suppressPackageStartupMessages(sys.source("site/_guide.R", h, chdir = TRUE)); a <- "t/results/a.csv"
  stopifnot(h$times(a, "job", "usual", "big") == "5.0x", h$times_range(a, "job", "usual", "quick") == "2.0x to 2.0x", h$times(a, "job", "usual", "huge") == "not measured",
    h$winner(a, "job") == "quick", h$secs(a, "job", "big") == "stopped, too much memory", h$column(a, c("usual", "big"), "job", "peak_rss_mb", h$fmt_gb) == c("1.0 GB", "more than 1.0 GB"),
    h$grid_of(a, c("usual", "big", "elsewhere", "absent"), "job")$job == c("10.0 s", "stopped, too much memory"))
  v <- paste(h$versus(a, "job", "usual"), collapse = "\n"); stopifnot(grepl("huge *[|]stopped, too much memory *[|]not measured", v), grepl("big *[|]stopped, too much memory *[|]5.0x faster", v))
  gone <- read_results(stopped = TRUE); stopifnot(nrow(gone) == 3, !anyNA(read_results()$seconds), sum(gone$method == "huge") == 2)
  unlink(br, recursive = TRUE)
} else message("ggplot2 is missing: the helpers of the guides are not tested")
cat("ok\n")
