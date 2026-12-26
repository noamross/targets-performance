# Readers for results of several platforms: a folder with one folder per platform label (bench/ci-results, or latest/ on the
# bench-results branch). Used by site/_data.R, site/guide-platforms.qmd and references/benchmarks.qmd. Base R only.

DIFF_MARK <- " †" # follows the name of a method whose output was not identical to the reference on some platform

# Rows with a time, at the largest n that each platform ran per task. `ratio` is the time relative to the fastest
# method for that task on that platform. With `stopped = TRUE`: the rows without a time instead, because the method
# was stopped at the memory cap.
platform_results <- function(dir, labels, stopped = FALSE) {
  rows <- list()
  for (label in labels) {
    files <- list.files(file.path(dir, label), pattern = "\\.csv$", recursive = TRUE, full.names = TRUE)
    for (f in grep("/results/", files, value = TRUE)) {
      d <- tryCatch(utils::read.csv(f, stringsAsFactors = FALSE), error = function(e) NULL)
      tcol <- intersect(c("median_s", "wall_s"), names(d))[1]
      if (is.null(d) || is.na(tcol) || !all(c("topic", "task", "n", "method") %in% names(d))) next
      rows[[length(rows) + 1]] <- data.frame(
        label = label, task = d$task, n = d$n, method = d$method,
        seconds = d[[tcol]], measure = tcol, file = substring(f, nchar(file.path(dir, label)) + 2),
        same = if ("identical_to_ref" %in% names(d)) as.logical(d$identical_to_ref) else NA,
        killed = if ("notes" %in% names(d)) grepl("KILLED", d$notes) else FALSE
      )
    }
  }
  d <- do.call(rbind, rows)
  if (stopped) return(d[is.na(d$seconds) & d$killed, ])
  d <- d[is.finite(d$seconds) & d$seconds > 0, ]
  d$method[is.na(d$method) | !nzchar(d$method)] <- "(unnamed)"
  d$n[is.na(d$n)] <- 0
  # Mark methods whose output was recorded as not identical to the reference on any platform.
  differs <- stats::ave(d$same %in% FALSE, d$file, d$task, d$method, FUN = any)
  d$method <- paste0(d$method, ifelse(differs, DIFF_MARK, ""))
  d <- d[d$n == stats::ave(d$n, d$label, d$task, d$file, FUN = max), ]
  key <- paste(d$label, d$task, d$file)
  d$ratio <- d$seconds / stats::ave(d$seconds, key, FUN = min)
  d$dir <- sub("/.*", "", d$file)
  d
}

# How often is the method that is fastest overall also the fastest on each platform? `d` comes from platform_results();
# `skip` names files whose methods are tied to a platform. Pipeline benchmarks are left out. Value:
#   res    the rows compared: tasks that two or more platforms ran, at the size that most of them ran
#   hit    the rows of the overall winner (smallest median ratio); `ratio` is how far it was behind the best there
#   worst  the largest of these ratios for each task
platform_agreement <- function(d, skip = character(0)) {
  res <- d[!d$file %in% skip & d$dir != "targets_mech" & d$method != "(unnamed)", ]
  res$key <- paste(res$file, res$task)
  res <- res[res$n == stats::ave(res$n, res$key, FUN = \(n) as.numeric(names(which.max(table(n))))), ]
  np <- tapply(res$label, res$key, \(l) length(unique(l))); res <- res[np[res$key] >= 2, ]
  res$ratio <- res$seconds / stats::ave(res$seconds, res$label, res$key, FUN = min)
  med <- stats::aggregate(ratio ~ key + method, res, stats::median)
  best <- do.call(rbind, lapply(split(med, med$key), \(d) d[which.min(d$ratio), ]))
  won <- merge(res, stats::setNames(best[c("key", "method")], c("key", "overall")), by = "key")
  hit <- won[won$method == won$overall, ]
  list(res = res, hit = hit, worst = tapply(hit$ratio, hit$key, max))
}

# The platforms on which the overall winner was at least `min_ratio` slower than the best there, worst first, one row per task
platform_exceptions <- function(agreement, min_ratio = 1.5) {
  ex <- agreement$hit[order(-agreement$hit$ratio), ]; ex <- ex[!duplicated(ex$key) & ex$ratio >= min_ratio, ]
  ex$best_there <- vapply(seq_len(nrow(ex)), \(i) { d <- agreement$res[agreement$res$key == ex$key[i] & agreement$res$label == ex$label[i], ]; d$method[which.min(d$seconds)] }, "")
  # The same method with another number of threads is no disagreement about the method
  bare <- \(m) gsub("(, )?(up to )?[0-9]+ threads?|threads? ?=? ?[0-9]+|_t[0-9]+\\b|_[0-9]+t(hreads?)?\\b", "", m, perl = TRUE)
  ex[bare(ex$overall) != bare(ex$best_there), ]
}

# Every pair of methods for the same task: the median advantage of the faster one over the platforms, and whether the order was the same on all of them
platform_pairs <- function(agreement) {
  res <- agreement$res
  do.call(rbind, lapply(split(res, res$key), function(d) {
    w <- tapply(log(d$seconds), list(d$label, d$method), stats::median); ms <- colnames(w); if (length(ms) < 2) return(NULL)
    cb <- utils::combn(ms, 2)
    do.call(rbind, lapply(seq_len(ncol(cb)), \(i) { x <- w[, cb[1, i]] - w[, cb[2, i]]; x <- x[!is.na(x)]; if (length(x) < 2) NULL else data.frame(med = exp(abs(stats::median(x))), same = all(x > 0) || all(x < 0)) }))
  }))
}
