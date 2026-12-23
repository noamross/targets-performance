# Helpers for the guide pages (guide-*.qmd). Every number on those pages is computed here from the
# results of all platforms that ran a benchmark or, until CI has run it, from the results committed
# in the repository (one local machine). source_note() says which.
source("_data.R")

# Rows of one results file, with a `platform` column
.rows <- new.env()
rows_of <- function(file) {
  if (is.null(.rows[[file]])) {
    read <- function(path, platform) if (file.exists(path)) cbind(platform = platform, utils::read.csv(path, stringsAsFactors = FALSE))
    d <- Filter(Negate(is.null), lapply(labels, \(l) read(file.path(br, "latest", l, file), l)))
    if (!length(d)) d <- list(read(file.path("..", file), "local"))
    if (is.null(d[[1]])) stop("no results for ", file, call. = FALSE)
    cols <- Reduce(intersect, lapply(d, names))
    .rows[[file]] <- do.call(rbind, lapply(d, \(x) x[cols]))
  }
  .rows[[file]]
}
is_local <- function(file) identical(unique(rows_of(file)$platform), "local")
platforms_in <- function(file) length(unique(rows_of(file)$platform))
# Seconds are shown for one platform: Linux x64 when CI ran it there
ref_platform <- function(d) if ("linux-x64" %in% d$platform) "linux-x64" else d$platform[1]

# "Source: ..." line under a table. Files from the same run share one description. `seconds = FALSE` when the
# table shows no times.
source_note <- function(..., seconds = TRUE) {
  files <- unique(c(...))
  link <- vapply(files, \(f) sprintf("[`%s`](%s/blob/%s/%s)", f, repo_url, if (is_local(f)) "main/bench" else paste0("bench-results/latest/", ref_platform(rows_of(f))), f), "")
  about <- vapply(files, function(f) {
    d <- rows_of(f); when <- paste(sort(unique(d$run_date)), collapse = ", ")
    if (is_local(f)) sprintf("one machine (%s, %s cores, R %s), run %s; not yet run on the other platforms", sub("^Darwin", "macOS", d$machine[1]), d$cores[1], d$r_version[1], when)
    else paste0(sprintf("%d platforms, run %s", platforms_in(f), when), if (seconds) paste("; seconds are from", ref_platform(d)))
  }, "")
  knitr::asis_output(paste0("\n\nSource: ", paste(vapply(unique(about), \(a) paste0(paste(link[about == a], collapse = ", "), ": ", a), ""), collapse = "; "), ".\n\n"))
}

pick_rows <- function(file, task, method = NULL, n = NULL) {
  d <- rows_of(file); d <- d[d$task == task & (is.null(n) | d$n %in% n), ]
  if (!is.null(method)) d <- d[d$method == method, ]
  if (!nrow(d)) stop(sprintf("no rows in %s for task '%s'%s", file, task, if (is.null(method)) "" else sprintf(", method '%s'", method)), call. = FALSE)
  d
}
seconds_col <- function(d) if ("median_s" %in% names(d)) "median_s" else "wall_s"

fmt_gb <- function(mb) sprintf("%.1f GB", mb / 1000)
# One value of a row as text. A row without a time was stopped at the memory cap; its peak is then a lower bound.
as_text <- function(r, value, format = fmt_s) {
  stopped <- isTRUE(grepl("KILLED", r$notes[1])); v <- r[[value]][1]
  if (!nrow(r) || (is.na(v) && !stopped)) "not run" else if (is.na(v)) "stopped, too much memory" else paste0(if (stopped) "more than ", format(v))
}

# How many times faster `fast` is than `slow`, on each platform, at the largest size that both finished there; NA when no platform finished both
gain <- function(file, task, slow, fast, n = NULL) {
  a <- pick_rows(file, task, slow, n); b <- pick_rows(file, task, fast, n); col <- seconds_col(a)
  m <- merge(a[c("platform", "n", col)], b[c("platform", "n", col)], by = c("platform", "n")); m <- m[!is.na(m[[3]]) & !is.na(m[[4]]), ]
  if (!nrow(m)) return(NA_real_)
  m <- m[m$n == stats::ave(m$n, m$platform, FUN = max), ]
  stats::setNames(m[[3]] / m[[4]], m$platform)
}
# The same as text: the median over platforms, e.g. "12x", and the range
times <- function(...) fmt_x(stats::median(gain(...)))
times_range <- function(...) { g <- gain(...); if (length(g) == 1) fmt_x(g) else paste(fmt_x(min(g)), "to", fmt_x(max(g))) }
# Seconds of one method on the platform that source_note() names
secs <- function(file, task, method, n = NULL) {
  d <- pick_rows(file, task, method, n); as_text(d[d$platform == ref_platform(rows_of(file)), ], seconds_col(d))
}

md_table <- function(d, ...) knitr::kable(d, format = "pipe", row.names = FALSE, ...)
code <- function(x) paste0("`", x, "`")

# All methods of one task against the usual one: seconds, and how many times faster (median over platforms, with
# the range). `base` is the method people start from; `show` maps stored method names to other labels.
versus <- function(file, task, base, show = NULL, drop = NULL, n = NULL, base_label = base) {
  d <- pick_rows(file, task, n = n); d <- d[!d$method %in% drop, ]; col <- seconds_col(d)
  many <- length(unique(d$platform)) > 1
  one <- function(m) {
    g <- gain(file, task, base, m, n); r <- stats::median(g); here <- d[d$method == m & d$platform == ref_platform(rows_of(file)), ]
    same <- if ("identical_to_ref" %in% names(d)) all(as.logical(d$identical_to_ref[d$method == m])) else NA
    out <- data.frame(Function = if (m %in% names(show)) show[[m]] else m, Time = as_text(here, col),
      gain = if (m == base) "" else if (is.na(r)) "not measured" else if (r >= 1) paste(fmt_x(r), "faster") else paste(fmt_x(1 / r), "slower"))
    if (many) out$Range <- if (m == base || is.na(r)) "" else paste(fmt_x(min(g)), "to", fmt_x(max(g)))
    out$`Same result` <- if (is.na(same)) "" else if (same) "yes" else "**no**"
    out$order <- if (is.na(r)) 0 else r
    out
  }
  out <- do.call(rbind, lapply(unique(d$method), one)); out <- out[order(out$order), ]; out$order <- NULL
  if (all(out$`Same result` == "")) out$`Same result` <- NULL
  names(out)[names(out) == "gain"] <- paste("Compared with", base_label)
  if (many) names(out)[names(out) == "Range"] <- "Range over platforms (times faster)"
  md_table(out)
}

# Fastest method of a task with the same result as the usual one. It has a time on the platform whose seconds are shown, and was stopped nowhere.
winner <- function(file, task, drop = NULL, n = NULL) {
  d <- pick_rows(file, task, n = n); col <- seconds_col(d); d$r <- d[[col]] / stats::ave(d[[col]], d$platform, FUN = \(s) min(s, na.rm = TRUE))
  bad <- c(drop, d$method[is.na(d[[col]])], if ("identical_to_ref" %in% names(d)) d$method[!as.logical(d$identical_to_ref)])
  here <- unique(d$method[d$platform == ref_platform(rows_of(file))]); d <- d[!d$method %in% bad & (d$method %in% here | !length(here)), ]
  names(which.min(tapply(d$r, d$method, stats::median)))
}

# One value of each method on the reference platform, and a table of them with a column per task
column <- function(file, methods, task, value = NULL, format = fmt_s) {
  d <- rows_of(file); d <- d[d$platform == ref_platform(d) & d$task == task, ]; if (is.null(value)) value <- seconds_col(d)
  vapply(unname(methods), \(m) as_text(d[d$method == m, ], value, format), "")
}
grid_of <- function(file, methods, tasks, value = NULL, format = fmt_s, first = "Method") {
  out <- data.frame(x = if (is.null(names(methods))) methods else names(methods)); names(out) <- first
  for (t in seq_along(tasks)) out[[if (is.null(names(tasks))) tasks[[t]] else names(tasks)[t]]] <- column(file, methods, tasks[[t]], value, format)
  out[!apply(out[-1] == "not run", 1, all), , drop = FALSE]
}

# Footnote with the source of a claim in data/sources/facts_*.csv
.facts <- do.call(rbind, lapply(Sys.glob("../../data/sources/facts_*.csv"), \(f) utils::read.csv(f, stringsAsFactors = FALSE)[c("key", "source_url", "retrieved", "quote_or_location")]))
cite <- function(key) {
  f <- .facts[.facts$key == key, ]; if (nrow(f) != 1) stop("facts key ", key, " matched ", nrow(f), " rows", call. = FALSE)
  sprintf("^[<%s>, retrieved %s: \"%s\"]", f$source_url, f$retrieved, gsub("\\", "\\\\", f$quote_or_location, fixed = TRUE)) # a backslash in a quote is not markup
}
