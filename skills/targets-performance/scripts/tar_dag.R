# Shape of a {targets} pipeline's build graph, weighted by last build times.
# Answers: how much can parallel workers help, and which chain bounds wall time?
# Usage (from the project root):
#   Rscript tar_dag.R [script=] [store=] [n=15] [workers=<1,2,4,8 up to cores, and cores>] [outdated=FALSE] [overhead=0]
# script and store default to the project's settings (_targets.yaml, else _targets.R and _targets).
# workers: predict wall time for each worker count (list scheduling on the DAG,
#   branches as separate tasks, longest-remaining-path first).
# outdated=TRUE: predict only what tar_make() would rebuild now (tar_outdated()). An upper limit: a target that reruns
#   and returns the same value stops the spread.
# overhead: seconds added per dispatched task (worker dispatch).
# The time of a target is that of its command in the last build plus, if the last build ran one target at a time,
#   the time it spent loading inputs and saving. After a parallel build, or one with failed targets, that part is
#   unknown and left out.
# Targets never built before count as 0 s and are listed.
# Read-only: tar_network(), tar_outdated(), tar_meta(); never builds anything. MB = bytes / 1e6.

here <- dirname(gsub("~+~", " ", sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)[1]), fixed = TRUE))
source(file.path(here, "_common.R"))
check_options("n", "workers", "outdated", "overhead")
n_show <- as.integer(kv("n", "15"))
default_workers <- {
  nc <- if (requireNamespace("parallelly", quietly = TRUE)) parallelly::availableCores() else parallel::detectCores()
  nc <- if (is.na(nc) || nc < 1) 1L else as.integer(nc)
  w <- c(1, 2, 4, 8)
  paste(sort(unique(c(w[w <= nc], nc))), collapse = ",")
}
workers <- as.integer(strsplit(kv("workers", default_workers), ",")[[1]])
only_outdated <- toupper(kv("outdated", "FALSE")) == "TRUE"
overhead <- as.numeric(kv("overhead", "0"))

meta <- read_meta("parent", "seconds", "bytes", "time", "children")
graph <- read_graph()
# Add the time each target spent outside its command: to its own row, and for a branch also to its pattern
outside <- outside_commands(meta)
if (!is.null(outside)) {
  extra <- c(tapply(outside$outside, outside$name, sum), tapply(outside$outside, outside$target, sum))
  extra <- extra[meta$name]
  meta$seconds <- meta$seconds + ifelse(is.na(extra), 0, extra)
}

# A pattern row's seconds already sum its current branches. Old branch rows stay
# in meta until tar_prune(), so keep only branches a pattern lists in `children`.
current <- unlist(meta$children[meta$type == "pattern"], use.names = FALSE)
branches <- meta[meta$type == "branch" & meta$name %in% current, ]
branch_sec <- tapply(branches$seconds, branches$parent, sum, na.rm = TRUE)
branch_n <- tapply(branches$seconds, branches$parent, length)
stems <- meta[meta$type != "branch", ]
sec <- setNames(stems$seconds, stems$name)
nodes <- graph$nodes
w <- ifelse(is.na(sec[nodes]), 0, sec[nodes])
names(w) <- nodes
edges <- graph$edges[graph$edges$from %in% nodes & graph$edges$to %in% nodes, ]

# Topological order (Kahn).
indeg <- setNames(integer(length(nodes)), nodes)
tab <- table(edges$to)
indeg[names(tab)] <- as.integer(tab)
children <- split(edges$to, factor(edges$from, levels = nodes))
parents <- split(edges$from, factor(edges$to, levels = nodes))
order <- character(0)
queue <- nodes[indeg == 0]
while (length(queue)) {
  v <- queue[[1]]
  queue <- queue[-1]
  order <- c(order, v)
  for (ch in children[[v]]) {
    indeg[[ch]] <- indeg[[ch]] - 1L
    if (indeg[[ch]] == 0L) queue <- c(queue, ch)
  }
}
if (length(order) < length(nodes)) stop("graph has a cycle or unparsed nodes")

# Depth (unweighted level) and earliest finish time (weighted longest path).
longest <- function(w) {
  finish <- setNames(numeric(length(nodes)), nodes)
  best_parent <- setNames(rep(NA_character_, length(nodes)), nodes)
  for (v in order) {
    ps <- parents[[v]]
    if (length(ps)) {
      k <- ps[which.max(finish[ps])]
      best_parent[[v]] <- k
      finish[[v]] <- finish[[k]] + w[[v]]
    } else {
      finish[[v]] <- w[[v]]
    }
  }
  path <- character(0)
  v <- names(which.max(finish))
  while (!is.na(v)) {
    path <- c(v, path)
    v <- best_parent[[v]]
  }
  list(finish = finish, path = path, crit = max(finish))
}
depth <- setNames(integer(length(nodes)), nodes)
for (v in order) if (length(parents[[v]])) depth[[v]] <- max(depth[parents[[v]]]) + 1L

# The same graph with every branch as a task of its own. The name of a pattern then stands for its end, a task of 0 s
# after its last branch. A pattern that maps over another one waits for it branch by branch, everything else waits for
# the end. Tasks are in an order in which each comes after those it waits for, and refer to each other by position.
pieces <- lapply(setNames(nodes, nodes), \(v) if (v %in% branches$parent) stems$children[[match(v, stems$name)]])
patterns <- setNames(graph$plan$pattern, graph$plan$name)
side_by_side <- function(v) { # the patterns over which v maps branch by branch
  if (is.null(pieces[[v]]) || !grepl("^map\\([^()]*\\)$", patterns[[v]])) return(character(0))
  Filter(\(p) length(pieces[[p]]) == length(pieces[[v]]), intersect(parents[[v]], names_in(patterns[[v]])))
}
tasks <- unlist(lapply(order, \(v) c(pieces[[v]], v)))
before <- lapply(order, function(v) {
  if (is.null(pieces[[v]])) return(list(match(parents[[v]], tasks)))
  side <- side_by_side(v)
  whole <- match(setdiff(parents[[v]], side), tasks)
  side <- vapply(side, \(p) match(pieces[[p]], tasks), integer(length(pieces[[v]])))
  side <- matrix(side, nrow = length(pieces[[v]]))
  c(lapply(seq_along(pieces[[v]]), \(i) c(whole, side[i, ])), list(match(pieces[[v]], tasks)))
}) |> unlist(recursive = FALSE)
after <- split(rep(seq_along(before), lengths(before)), factor(unlist(before), levels = seq_along(tasks)))
is_end <- !vapply(pieces[tasks], is.null, NA) # FALSE for branches, which have no pieces
task_sec <- ifelse(is_end, 0, c(sec, setNames(branches$seconds, branches$name))[tasks])
task_sec[is.na(task_sec)] <- 0

lp <- longest(w)
task_end <- numeric(length(tasks))
for (i in seq_along(tasks)) task_end[i] <- task_sec[i] + max(0, task_end[before[[i]]])
crit_par <- max(task_end)
finish <- lp$finish
path <- lp$path
crit <- lp$crit
total <- sum(w)

width <- table(depth)
cat(sprintf("targets: %d  edges: %d  levels: %d  max width: %d (level %s)\n",
            length(nodes), nrow(edges), length(width), max(width), names(width)[which.max(width)]))
cat(sprintf("total seconds: %.1f  critical path: %.1f s  max useful speedup (total / critical): %.1fx\n",
            total, crit, if (crit > 0) total / crit else NA))
cat(if (is.null(outside)) {
  paste0("  commands only. Time to load inputs and save values is NOT included, because ", no_outside, ".\n  tar_profile.R estimates it; a serial build measures it.\n")
} else {
  sprintf("  of which %.1f s outside commands (load inputs, save), measured in the last build for the %d targets and branches it built\n",
          sum(outside$outside), nrow(outside))
})
if (any(is_end)) {
  cat(sprintf("with every dynamic branch in parallel: critical path %.1f s, max useful speedup %.1fx\n",
              crit_par, if (crit_par > 0) total / crit_par else NA))
}
cat(if (any(is_end)) "  -> the second ratio is the limit" else "  -> this ratio is the limit", " for any number of workers; beyond it only a shorter critical path helps.\n\n", sep = "")

cat("critical path (seconds, cumulative):\n")
print(data.frame(target = path, seconds = round(w[path], 2), cumulative = round(finish[path], 1)), row.names = FALSE)

cat("\nwidth by level (targets that could run together if inputs were ready):\n")
lvl <- data.frame(level = as.integer(names(width)), n = as.integer(width),
                  seconds = round(as.numeric(tapply(w, depth, sum)[names(width)]), 1))
print(utils::head(lvl, 40), row.names = FALSE)

# Time-weighted parallelism: at each moment of an ideal schedule (infinite
# workers, every target starts as soon as its parents finish), how many run?
start <- finish - w
busy <- w > 0
if (any(busy)) {
  ev <- sort(unique(c(start[busy], finish[busy])))
  mids <- (head(ev, -1) + tail(ev, -1)) / 2
  running <- vapply(mids, \(t) sum(start[busy] <= t & finish[busy] > t), integer(1))
  dur <- diff(ev)
  q <- function(k) sum(dur[running >= k]) / sum(dur)
  cat(sprintf("\nideal schedule: peak concurrency %d; share of wall time with >=2 running %.0f%%, >=4 %.0f%%, >=8 %.0f%%\n",
              max(running), 100 * q(2), 100 * q(4), 100 * q(8)))
}

if (length(branch_sec)) {
  cat("\ndynamic branches (inner parallelism available to workers):\n")
  print(data.frame(pattern = names(branch_sec), branches = as.integer(branch_n[names(branch_sec)]),
                   seconds = round(as.numeric(branch_sec), 1),
                   median_branch_s = round(as.numeric(tapply(branches$seconds, branches$parent, median)[names(branch_sec)]), 3)),
        row.names = FALSE)
}

fan <- data.frame(target = nodes, MB = round(stems$bytes[match(nodes, stems$name)] / 1e6, 1),
                  downstream = lengths(children[nodes]))
fan <- fan[!is.na(fan$MB) & fan$downstream > 0, ]
fan <- fan[order(-fan$MB * fan$downstream), ]
cat("\nlarge objects by fan-out (MB x direct downstream targets, targets-only network, as in tar_profile.R;\n",
    " each downstream target loads it unless memory is persistent or shared; tar_profile.R also counts loads per branch):\n", sep = "")
print(utils::head(fan, n_show), row.names = FALSE)

# Predicted wall time ----
# Which tasks run: all, or those that tar_outdated() names. It leaves out the branches of a pattern when something
# upstream is outdated: then the branches run that map over a running branch, or all if the pattern waits for more.
runs <- !is_end
if (only_outdated) {
  outdated <- targets::tar_outdated(script = script, store = store, targets_only = TRUE, branches = TRUE, reporter = "silent")
  runs[] <- FALSE
  for (v in intersect(order, outdated)) {
    i <- match(c(pieces[[v]], if (is.null(pieces[[v]])) v), tasks)
    runs[i] <- tasks[i] %in% outdated
    if (any(runs[i])) next
    side <- side_by_side(v)
    follows <- Reduce(`|`, lapply(side, \(p) runs[match(pieces[[p]], tasks)]), logical(length(i)))
    runs[i] <- follows | !any(follows) | any(setdiff(parents[[v]], side) %in% outdated)
  }
}
unknown <- intersect(nodes[is.na(sec[nodes])], tasks[runs])
seconds <- ifelse(runs, task_sec + overhead, 0)

# A free worker takes the ready task with the longest path below it
below <- numeric(length(tasks))
for (i in rev(seq_along(tasks))) below[i] <- seconds[i] + max(0, below[after[[i]]])
simulate <- function(k) {
  waits_for <- lengths(before)
  ready <- integer(0)
  # Tasks that wait for nothing more; those that do not run let the next ones start at once
  release <- function(todo) {
    while (length(todo)) {
      ready <<- c(ready, todo[runs[todo]])
      following <- unlist(after[todo[!runs[todo]]], use.names = FALSE)
      for (j in following) waits_for[j] <<- waits_for[j] - 1L
      todo <- unique(following[waits_for[following] == 0L])
    }
  }
  release(which(waits_for == 0L))
  working <- integer(0)
  until <- numeric(0)
  now <- 0
  while (length(ready) || length(working)) {
    if (length(ready) && length(working) < k) {
      j <- which.max(below[ready])
      working <- c(working, ready[j])
      until <- c(until, now + seconds[ready[j]])
      ready <- ready[-j]
      next
    }
    i <- which.min(until)
    now <- until[i]
    following <- after[[working[i]]]
    working <- working[-i]
    until <- until[-i]
    for (j in following) waits_for[j] <- waits_for[j] - 1L
    release(following[waits_for[following] == 0L])
  }
  now
}

if (!any(runs)) {
  cat("\npredicted wall time: nothing to build (all targets up to date)\n")
  quit(save = "no")
}
cat(sprintf("\npredicted wall time (%s; %d tasks; overhead %.2f s/task):\n",
            if (only_outdated) "outdated targets only" else "full rebuild", sum(runs), overhead))
pred <- data.frame(workers = workers, seconds = vapply(workers, simulate, numeric(1)))
pred$speedup <- ifelse(pred$seconds > 0, round(sum(seconds) / pred$seconds, 2), NA) # against one worker
pred$seconds <- round(pred$seconds, 1)
print(pred, row.names = FALSE)
if (length(unknown)) cat("no previous build time (counted as 0 s):", paste(head(unknown, 20), collapse = ", "), "\n")
cat("speedup = against one target at a time. Assumes each target takes its last build time and workers are free to start.\n",
    "Excludes worker startup, data transfer to workers and memory limits. Compare with the real run.\n", sep = "")
r <- reads(meta, graph)
r <- r[r$in_main & r$loads > 1, ]
r$MB <- round(stems$bytes[match(r$from, stems$name)] / 1e6, 1)
r <- r[!is.na(r$MB) & r$MB >= 1, ]
if (nrow(r)) cat("NOT parallel with crew: the main process loads ", paste0(r$from, " (", r$MB, " MB) for each of the ", r$loads, " branches of ", r$to, collapse = ", "),
                 ".\n  Expect a longer build than predicted. retrieval = \"worker\" on the pattern, or reading a part of a file in each branch, avoids it.\n", sep = "")
