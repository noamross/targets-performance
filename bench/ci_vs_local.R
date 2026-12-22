# List the tasks where the method that is fastest in the local rows loses on the CI platforms. The references
# quote local rows, so a number from one of these tasks must not stand as general advice.
# Usage (from bench/, after ci_results.R):
#   Rscript ci_vs_local.R [min_ratio=1.5] [min_platforms=5] [ci=ci-results] [out=<file.csv>]
# `slower` is the time of the local winner divided by the time of the platform's own winner, over the methods
# that the local rows have: the median and the largest value over the platforms.

args <- commandArgs(trailingOnly = TRUE)
kv <- function(key, default) {
  hit <- grep(paste0("^", key, "="), args, value = TRUE)
  if (length(hit)) sub("^[^=]+=", "", hit[[1]]) else default
}
min_ratio <- as.numeric(kv("min_ratio", "1.5"))
min_platforms <- as.numeric(kv("min_platforms", "5"))
platforms <- list.dirs(kv("ci", "ci-results"), recursive = FALSE)
if (!length(platforms)) stop("no CI results here: run ci_results.R first", call. = FALSE)

# Best time per task and method; rows that compare thread counts are not methods
read_times <- function(file) {
  d <- if (file.exists(file)) tryCatch(utils::read.csv(file), error = function(e) NULL)
  time <- intersect(c("median_s", "wall_s"), names(d))
  if (!length(time) || !all(c("task", "n", "method") %in% names(d))) return(NULL)
  d$s <- d[[time[1]]]
  d <- d[!is.na(d$s) & !grepl("^threads_", d$method), ]
  if (nrow(d)) stats::aggregate(s ~ task + n + method, d, min)
}
compare <- function(file) {
  local <- read_times(file)
  if (is.null(local)) return(NULL)
  remote <- lapply(platforms, function(p) read_times(file.path(p, file)))
  one <- function(l) {
    if (nrow(l) < 2) return(NULL)
    best <- l$method[which.min(l$s)]
    seen <- lapply(remote, function(r) {
      r <- r[r$task == l$task[1] & r$n == l$n[1] & r$method %in% l$method, ]
      if (NROW(r) > 1 && best %in% r$method) list(slower = r$s[r$method == best] / min(r$s), winner = r$method[which.min(r$s)])
    })
    seen <- Filter(Negate(is.null), seen)
    if (length(seen) < min_platforms) return(NULL)
    slower <- vapply(seen, `[[`, 0, "slower")
    winners <- sort(table(vapply(seen, `[[`, "", "winner")), decreasing = TRUE)
    data.frame(file = file, task = l$task[1], n = l$n[1], fastest_here = best, fastest_on_ci = names(winners)[1],
      slower = round(stats::median(slower), 2), slower_max = round(max(slower), 1), platforms = length(seen))
  }
  do.call(rbind, lapply(split(local, list(local$task, local$n), drop = TRUE), one))
}
res <- do.call(rbind, lapply(Sys.glob("*/results/*.csv"), compare))
if (is.null(res)) stop("no task has rows here and on ", min_platforms, " platforms", call. = FALSE)
lost <- res[res$slower >= min_ratio, ]
lost <- lost[order(-lost$slower), ]
if (nzchar(kv("out", ""))) utils::write.csv(res, kv("out", ""), row.names = FALSE)
cat(sprintf("%d tasks compared on up to %d platforms. Local winner within 10%% of the CI winner: %d. At least %gx slower on the median platform: %d.\n",
  nrow(res), length(platforms), sum(res$slower <= 1.1), min_ratio, nrow(lost)))
options(width = 220)
if (nrow(lost)) print(lost, row.names = FALSE, right = FALSE)
