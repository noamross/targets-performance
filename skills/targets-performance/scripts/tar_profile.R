#!/usr/bin/env Rscript
# Read-only profile of a {targets} store: slow, big, branched and often-read targets, and time outside commands.
# Usage (from the project root):
#   Rscript tar_profile.R [store=] [script=] [n=20] [measure=target1,target2] [trust=FALSE]
# store and script default to the project's settings (_targets.yaml, else _targets and _targets.R). The script is
#   run to get the graph; script=none skips that, and with it the counts of readers.
# store and n may also be given by position: Rscript tar_profile.R _targets 20
# measure= times one real tar_read() of these targets. Default: every target of 5 MB or more on disk that is read
#   3 times or more. measure=none reads nothing.
# trust=TRUE also reads tar_format() targets and content-addressed stores. That runs code saved in the store: ask
#   the user first.
# "downstream" = direct downstream targets (same count as tar_dag.R). "loads" = reads of the object by them: one
#   each, or one per branch for a pattern that does not map over the object. For a branch: reads of that branch.
# Builds and writes nothing. MB = bytes / 1e6.

here <- dirname(gsub("~+~", " ", sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)[1]), fixed = TRUE))
source(file.path(here, "_common.R"))
check_options("n", "measure", plain = TRUE)
positional <- args[!grepl("=", args, fixed = TRUE)]
if (length(positional)) store <- positional[[1]]
n <- as.integer(kv("n", if (length(positional) > 1) positional[[2]] else "20"))
if (!dir.exists(store)) stop("store not found: ", store)
if (script != "none" && !file.exists(script)) {
  if (!is.na(kv("script"))) stop("script not found: ", script)
  script <- "none"
}

m <- read_meta("format", "seconds", "bytes", "time", "parent", "children")
m <- m[m$type %in% c("stem", "pattern", "branch"), , drop = FALSE]

fmt <- function(x, d = 1) formatC(x, format = "f", digits = d, big.mark = ",")
mb <- function(b) fmt(b / 1e6, 1)
# custom formats store long encoded strings; show as "custom"
short_fmt <- function(f) ifelse(grepl("^format_custom", f), "custom", f)

is_branch <- m$type == "branch"
# old branch rows stay in the metadata until tar_prune(); a pattern lists its current ones
current <- unlist(m$children[m$type == "pattern"], use.names = FALSE)
# pattern rows already hold their branches; count them once
tot_sec <- sum(m$seconds[!is_branch], na.rm = TRUE)
tot_bytes <- sum(m$bytes[!is_branch], na.rm = TRUE)
tm <- m$time[!is.na(m$time)]

cat("store:", normalizePath(store), "\n")
cat("targets:", sum(!is_branch), " branches (current):", sum(m$name[is_branch] %in% current), "\n")
cat("seconds in commands:", fmt(tot_sec), " total MB:", mb(tot_bytes), "\n")
if (length(tm)) cat("time stamps:", format(min(tm)), "to", format(max(tm)), "\n")

outside <- outside_commands(m)
if (is.null(outside)) {
  cat("time outside commands: cannot be read from the time stamps, because ", no_outside, "\n", sep = "")
} else {
  by <- sort(tapply(outside$outside, outside$target, sum), decreasing = TRUE)
  by <- utils::head(by[by >= 0.1], 5)
  cat(sprintf("last build, %d targets and branches, one at a time: %s s in commands, %s s outside them (load inputs, save, overhead)\n",
              nrow(outside), fmt(sum(outside$seconds)), fmt(sum(outside$outside))))
  if (length(by)) cat("  most outside its command:", paste0(names(by), " ", fmt(by), " s", collapse = ", "), "\n")
}
cat("\n")

show_top <- function(d, key, title) {
  d <- d[!is.na(d[[key]]), , drop = FALSE]
  d <- d[order(-d[[key]]), , drop = FALSE]
  d <- utils::head(d, n)
  cat(title, "\n", sep = "")
  if (!nrow(d)) { cat("  (none)\n\n"); return(invisible()) }
  out <- data.frame(
    name = d$name, type = d$type, format = short_fmt(d$format),
    seconds = fmt(d$seconds, 2), MB = mb(d$bytes),
    pct_sec = fmt(100 * d$seconds / tot_sec, 1)
  )
  print(out, row.names = FALSE, right = FALSE)
  cat("\n")
}

top_m <- m[!is_branch, , drop = FALSE]
show_top(top_m, "seconds", sprintf("top %d by seconds (pct = share of total seconds, all rows):", n))
show_top(top_m, "bytes", sprintf("top %d by bytes (pct = share of total seconds):", n))

# Branches: aggregate per pattern parent.
b <- m[is_branch & m$name %in% current, , drop = FALSE]
if (nrow(b)) {
  agg <- do.call(rbind, lapply(split(b, b$parent), function(x) {
    data.frame(
      parent = x$parent[1], branches = nrow(x),
      sum_sec = sum(x$seconds, na.rm = TRUE),
      median_sec = stats::median(x$seconds, na.rm = TRUE),
      MB = sum(x$bytes, na.rm = TRUE) / 1e6
    )
  }))
  agg <- agg[order(-agg$sum_sec), , drop = FALSE]
  cat("branched targets (pattern parents):\n")
  print(data.frame(
    parent = agg$parent, branches = agg$branches,
    sum_sec = fmt(agg$sum_sec, 2), median_sec = fmt(agg$median_sec, 3),
    MB = fmt(agg$MB, 1),
    flag = ifelse(agg$median_sec < 0.5 & agg$branches > 100, "many tiny branches", "")
  ), row.names = FALSE, right = FALSE)
  cat("\n")
}

# Formats on big objects.
big <- m[!is_branch & !is.na(m$bytes) & m$bytes > 5e8 & m$format %in% c("rds", "qs"), , drop = FALSE]
if (nrow(big)) {
  cat("big objects (>500 MB) in rds/qs format, consider a faster or partial format:\n")
  print(data.frame(name = big$name, format = short_fmt(big$format), MB = mb(big$bytes)), row.names = FALSE)
  cat("\n")
}

# Stored values and how often they are read
h <- m[(m$type == "stem" | m$name %in% current) & !is.na(m$bytes) & !m$format %in% c("file", "url"), , drop = FALSE]
r <- if (script != "none") tryCatch(reads(m, read_graph()), error = function(e) {
  cat("no counts of readers, because ", script, " could not be read: ", conditionMessage(e), "\n\n", sep = "")
  NULL
})
if (!is.null(r)) {
  owner <- ifelse(h$type == "branch", h$parent, h$name)
  h$downstream <- unname(c(table(r$from))[owner])
  h$loads <- unname(c(tapply(r$loads, r$from, sum))[owner])
  h$downstream[is.na(h$downstream)] <- 0
  h$loads[is.na(h$loads)] <- 0
} else {
  h$downstream <- NA_integer_
  h$loads <- 1
  if (script == "none") cat("(no graph: give script= for counts of readers; below, 1 load per target)\n\n")
}

# Read the targets that are read most. Bytes on disk say little about size in memory and time to load.
measure <- kv("measure")
to_read <- if (identical(measure, "none")) character(0) else
  if (!is.na(measure)) strsplit(measure, ",")[[1]] else h$name[h$bytes >= 5e6 & h$loads >= 3]
unknown <- setdiff(to_read, m$name)
if (length(unknown)) stop("not in the store: ", paste(unknown, collapse = ", "))
available <- free_memory()
h$read_s <- NA_real_
if (length(to_read)) {
  cat("one real read of ", if (is.na(measure)) "each target of 5 MB or more that is read 3 times or more" else "the targets in measure=", ":\n", sep = "")
  for (name in to_read) {
    row <- m[m$name == name, ]
    if (is.na(measure) && row$bytes * 10 > available) {
      cat("  ", name, ": not read, may not fit in the available memory\n", sep = "")
      next
    }
    gc()
    s <- system.time(x <- tryCatch(read_target(name), error = identity))[["elapsed"]]
    if (inherits(x, "error")) {
      cat("  ", name, ": not read. ", conditionMessage(x), "\n", sep = "")
      next
    }
    k <- match(name, h$name)
    h$read_s[k] <- s
    cat(sprintf("  %s: %s MB on disk, %.0f MB in memory, %.2f s per read%s\n", name, mb(row$bytes), as.numeric(utils::object.size(x)) / 1e6, s,
                if (is.na(k) || is.null(r)) "" else sprintf(", %.0f downstream targets, %.0f loads (%.0f s)", h$downstream[k], h$loads[k], h$loads[k] * s)))
    rm(x)
  }
  cat("  Many loads of a big object: tar_partial.R shows which columns and rows each reader uses.\n\n")
}

# tar_meta()$seconds covers the command only. Estimate time to save and load per target from its bytes and the
# measured throughput of its format, or from the read above.
tp <- utils::read.csv(file.path(here, "..", "format-throughput.csv"))
tp <- tp[tp$object %in% c("a_numdf", "b_chartbl"), ]
# conservative: the slower of numeric and character-heavy tables
rate <- function(f, col) {
  f <- ifelse(grepl("^format_custom", f), "qs", f)
  r <- tapply(tp[[col]], tp$format, min)
  unname(ifelse(f %in% names(r), r[f], NA))
}
mbytes <- h$bytes / 2^20
h$est_save <- mbytes / rate(h$format, "save_mb_per_s")
h$est_load <- h$loads * ifelse(is.na(h$read_s), mbytes / rate(h$format, "load_mb_per_s"), h$read_s)
h$hidden <- h$est_save + h$est_load
cat(sprintf("estimate per target: save %.1f s + loads %.1f s, against %.1f s in commands\n",
            sum(h$est_save, na.rm = TRUE), sum(h$est_load, na.rm = TRUE), tot_sec))
cat("  Estimates from bytes run low for tables with much text. A target with persistent memory loads once per process.\n")
top_h <- utils::head(h[order(-h$hidden), , drop = FALSE], n)
print(data.frame(name = top_h$name, format = short_fmt(top_h$format), MB = mb(top_h$bytes),
                 downstream = top_h$downstream, loads = round(top_h$loads, 1), est_save_s = fmt(top_h$est_save, 2),
                 est_load_s = fmt(top_h$est_load, 2), command_s = fmt(top_h$seconds, 2)),
      row.names = FALSE, right = FALSE)
if (any(top_h$format %in% "rds" & top_h$hidden > 1)) {
  sp <- range(tp$save_mb_per_s[tp$format == "qs"] / tp$save_mb_per_s[tp$format == "rds"])
  cat(sprintf("  rds (gzip) targets above: format = \"qs\" saved %.0f-%.0fx faster in format-throughput.csv.\n", sp[1], sp[2]))
}
cat("  Worker start-up is not in these numbers either: run startup_cost.R.\n")
