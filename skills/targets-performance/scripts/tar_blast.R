# What does editing one function cost? For each project function or global object: how many targets rerun after an
# edit, and the time their commands took in the last build. Time to load and save comes on top.
# Usage (from the project root): Rscript tar_blast.R [script=] [store=] [n=15]
#   script and store default to the project's settings (_targets.yaml, else _targets.R and _targets).
# direct = targets whose command uses it, itself or through other functions. targets_rerun = these and all targets
# downstream: an upper bound, since a rerun that returns the same value stops the spread.
# Read-only; builds nothing.

here <- dirname(gsub("~+~", " ", sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)[1]), fixed = TRUE))
source(file.path(here, "_common.R"))
check_options("n")
n <- as.integer(kv("n", "15"))

meta <- read_meta("seconds")
net <- targets::tar_network(script = script, store = store, targets_only = FALSE, outdated = FALSE, reporter = "silent")
is_target <- net$vertices$name[net$vertices$type %in% c("stem", "pattern")]
below <- split(net$edges$to, net$edges$from)
sec <- stats::setNames(meta$seconds, meta$name)

# Everything that depends on x. through = which nodes to pass
reach <- function(x, through = net$vertices$name) {
  seen <- character(0)
  todo <- x
  while (length(todo)) {
    todo <- setdiff(unlist(below[intersect(todo, c(x, through))], use.names = FALSE), seen)
    seen <- c(seen, todo)
  }
  intersect(seen, is_target)
}
globals <- setdiff(net$vertices$name, is_target)
if (!length(globals)) {
  cat("no project functions or global objects in this pipeline\n")
  quit(save = "no")
}
cost <- do.call(rbind, lapply(globals, function(g) {
  rerun <- reach(g)
  data.frame(edit = g, direct = length(reach(g, through = globals)), targets_rerun = length(rerun), seconds = round(sum(sec[rerun], na.rm = TRUE), 1))
}))
total <- sum(sec[is_target], na.rm = TRUE)
cost$pct_of_commands <- round(100 * cost$seconds / total)
cat(sprintf("%d targets, %.1f s in commands. An edit reruns at most:\n", length(is_target), total))
print(utils::head(cost[order(-cost$seconds, -cost$targets_rerun), ], n), row.names = FALSE)
