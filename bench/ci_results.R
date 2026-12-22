# Pull CI benchmark results from the bench-results branch and flag what changed.
# Usage (from bench/):
#   Rscript ci_results.R [ref=origin/bench-results] [fetch=TRUE] [out=ci-results] [threshold=1.25]
# Copies latest/<label>/ to <out>/<label>/ (replacing it), then compares each
# label's latest full run with the one before (index.csv) and writes
# <out>/flags.csv, one row per change:
#   failed   a script that failed in CI
#   median   "a: x2.00": method a takes 2 times as long, compared with the rest of its topic on the same machine
#   fastest  "a -> b (x1.33)": b is the fastest method now, a needs 1.33 times as long
# Changes up to `threshold` are left out. `platforms` of the `of` platforms agree. Runners differ from run to run,
# so only the `shared` changes (more than half of the platforms, or a failure) are printed.

args <- commandArgs(trailingOnly = TRUE)
kv <- function(key, default) {
  hit <- grep(paste0("^", key, "="), args, value = TRUE)
  if (length(hit)) sub("^[^=]+=", "", hit[[1]]) else default
}
ref <- kv("ref", "origin/bench-results")
out <- kv("out", "ci-results")
threshold <- as.numeric(kv("threshold", "1.25"))
repo <- kv("repo", ".")

git <- function(...) {
  err <- tempfile()
  on.exit(unlink(err))
  res <- suppressWarnings(system2(
    "git",
    c("-C", shQuote(repo), ...),
    stdout = TRUE,
    stderr = err
  ))
  if (!is.null(attr(res, "status"))) {
    stop(
      "git ",
      paste(c(...), collapse = " "),
      " failed:\n",
      paste(readLines(err, warn = FALSE), collapse = "\n"),
      call. = FALSE
    )
  }
  res
}
# Pathspecs (ls-tree, archive) resolve against the working directory; use the top level.
repo <- git("rev-parse", "--show-toplevel")
if (toupper(kv("fetch", "TRUE")) == "TRUE") {
  invisible(git("fetch", "origin", "bench-results:refs/remotes/origin/bench-results"))
}
show_csv <- function(path) {
  txt <- tryCatch(git("show", paste0(ref, ":", path)), error = function(e) NULL)
  if (is.null(txt) || !length(txt)) {
    return(NULL)
  }
  utils::read.csv(text = paste(txt, collapse = "\n"), stringsAsFactors = FALSE)
}

topic_refs <- c(
  fastfns = "fast-functions",
  vectorize = "vectorization",
  storage = "storage-formats",
  targets_mech = "memory, branching, parallelism, shared-inputs, iteration",
  startup = "parallelism",
  remote = "remote-data, query-order",
  blas = "environment",
  models = "models; site: guide-models",
  textfiles = "storage-formats; site: guide-files",
  repeatable = "query-order, parallelism; site: guide-repeatable",
  tests = "scripts/ of the skill, bench/run_suite.R"
)

# Copy latest/ into out/
files <- git("ls-tree", "-r", "--name-only", ref, "--", "latest")
labels <- unique(sub(
  "^latest/([^/]+)/.*",
  "\\1",
  grep("^latest/[^/]+/", files, value = TRUE)
))
if (!length(labels)) {
  stop("no labels under latest/ in ", ref, call. = FALSE)
}
# git archive keeps any binary files intact
tmp <- tempfile("ci-results-")
dir.create(tmp)
archive <- file.path(tmp, "latest.tar")
invisible(git(
  "archive",
  "--format=tar",
  "-o",
  shQuote(normalizePath(archive, mustWork = FALSE)),
  ref,
  "latest"
))
utils::untar(archive, exdir = tmp)
dir.create(out, recursive = TRUE, showWarnings = FALSE)
for (label in labels) {
  unlink(file.path(out, label), recursive = TRUE)
  file.copy(file.path(tmp, "latest", label), out, recursive = TRUE)
}
unlink(tmp, recursive = TRUE)
cat(sprintf(
  "copied %d labels to %s/: %s\n",
  length(labels),
  out,
  paste(labels, collapse = ", ")
))

# Compare with the previous run per label
key_cols <- c("topic", "task", "n", "method")
timing_tables <- function(prefix) {
  fs <- grep(
    paste0("^", prefix, "[^/]+/results/[^/]+\\.csv$"),
    files_all,
    value = TRUE
  )
  tabs <- lapply(fs, function(f) {
    d <- show_csv(f)
    if (is.null(d) || !all(c(key_cols, "median_s") %in% names(d))) {
      return(NULL)
    }
    d <- d[, c(key_cols, "median_s")]
    d$file <- basename(f)
    d
  })
  do.call(rbind, tabs)
}
files_all <- git("ls-tree", "-r", "--name-only", ref)
index <- show_csv("index.csv")
# Test runs of a few scripts (scope "partial") are not compared
if (!is.null(index) && "scope" %in% names(index)) {
  index <- index[index$scope == "full", , drop = FALSE]
}
seen <- list()
add <- function(label, topic, task, kind, change, factor) {
  if (length(task)) seen[[length(seen) + 1]] <<- data.frame(label, topic, task, kind, change, factor)
}
compared <- character(0)
for (label in labels) {
  log <- show_csv(paste0("latest/", label, "/ci/run_log.csv"))
  if (!is.null(log)) {
    bad <- log[!log$status %in% c(0, -1), ]
    add(label, bad$topic, bad$script, "failed", trimws(paste("status", bad$status, bad$killed)), NA)
  }
  runs <- sort(unique(index$run[index$label == label]), decreasing = TRUE)
  if (length(runs) < 2) {
    next
  }
  new <- timing_tables(paste0("runs/", runs[1], "/", label, "/"))
  old <- timing_tables(paste0("runs/", runs[2], "/", label, "/"))
  if (is.null(new) || is.null(old)) {
    next
  }
  compared <- c(compared, label)
  m <- merge(old, new, by = c(key_cols, "file"), suffixes = c("_old", "_new"))
  m <- m[
    is.finite(m$median_s_old) & is.finite(m$median_s_new) & m$median_s_old > 0,
  ]
  r <- m$median_s_new / m$median_s_old
  r <- r / stats::ave(r, m$topic, FUN = stats::median)
  i <- which(r > threshold | r < 1 / threshold)
  add(label, m$topic[i], paste(m$task, m$n)[i], "median", paste(m$method, r > 1, sep = "\r")[i], r[i])
  for (d in split(m, paste(m$topic, m$task, m$n, sep = "\r"))) {
    was <- d[which.min(d$median_s_old), ]
    now <- d[which.min(d$median_s_new), ]
    lost <- was$median_s_new / now$median_s_new
    if (lost > threshold) {
      add(label, d$topic[1], paste(d$task[1], d$n[1]), "fastest", paste(was$method, "->", now$method), lost)
    }
  }
}

flag_df <- data.frame(
  topic = character(), task = character(), kind = character(), detail = character(), platforms = integer(),
  of = integer(), shared = logical(), labels = character(), reference = character()
)
if (length(seen)) {
  s <- do.call(rbind, seen)
  flag_df <- do.call(rbind, lapply(split(s, paste(s$topic, s$task, s$kind, s$change, sep = "\r")), function(d) {
    x <- sprintf("x%.2f", stats::median(d$factor))
    n <- length(unique(d$label))
    data.frame(
      topic = d$topic[1],
      task = d$task[1],
      kind = d$kind[1],
      detail = switch(
        d$kind[1],
        failed = d$change[1],
        median = paste0(sub("\r.*", "", d$change[1]), ": ", x),
        fastest = paste0(d$change[1], " (", x, ")")
      ),
      platforms = n,
      of = length(compared),
      shared = d$kind[1] == "failed" || n > length(compared) / 2,
      labels = toString(unique(d$label)),
      reference = if (d$topic[1] %in% names(topic_refs)) topic_refs[[d$topic[1]]] else d$topic[1]
    )
  }))
  flag_df <- flag_df[order(flag_df$kind != "failed", -flag_df$platforms, flag_df$topic, flag_df$task, flag_df$kind), ]
}
utils::write.csv(flag_df, file.path(out, "flags.csv"), row.names = FALSE)
shared <- flag_df[flag_df$shared, ]
writeLines(sprintf(
  "%s | %s | %s | %s [%s]", shared$topic, shared$task, shared$detail,
  ifelse(shared$kind == "failed", shared$labels, paste(shared$platforms, "of", shared$of, "platforms")),
  shared$reference
))
cat(sprintf(
  "%d change%s shared by most platforms or failed; %d other change%s in %s/flags.csv\n",
  nrow(shared), if (nrow(shared) == 1) "" else "s",
  nrow(flag_df) - nrow(shared), if (nrow(flag_df) - nrow(shared) == 1) "" else "s", out
))
