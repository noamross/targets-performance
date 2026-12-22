# Helpers for the scripts in this folder, which source this file. Not meant to be run.

args <- commandArgs(trailingOnly = TRUE)
options(width = 160) # keep the rows of a table on one line

# Value of key=value on the command line
kv <- function(key, default = NA_character_) {
  hit <- grep(paste0("^", key, "="), args, value = TRUE)
  if (length(hit)) sub("^[^=]+=", "", hit[[1]]) else default
}
# Stops at an option that the script does not have: after a typing error it would report on another pipeline.
# plain = TRUE: the script also takes arguments without "=".
check_options <- function(..., plain = FALSE) {
  known <- c("script", "store", "trust", ...)
  wrong <- args[ifelse(grepl("=", args, fixed = TRUE), !sub("=.*", "", args) %in% known, !plain)]
  if (length(wrong)) stop("unknown: ", toString(wrong), ". This script has the options ", toString(paste0(known, "=")), call. = FALSE)
}
# Defaults are the project's own settings (_targets.yaml), else _targets.R and _targets
script <- kv("script", targets::tar_config_get("script"))
store <- kv("store", targets::tar_config_get("store"))

# Reading a tar_format() target or a content-addressed store runs code saved in the store. Since targets 1.12.1
# Rscript may do that only with TAR_ASK=false, which trust=TRUE sets.
if (toupper(kv("trust", "FALSE")) == "TRUE") Sys.setenv(TAR_ASK = "false")
read_target <- function(name) {
  tryCatch(targets::tar_read_raw(name, store = store), error = function(e) {
    if (!grepl("TAR_ASK", conditionMessage(e), fixed = TRUE)) stop(e)
    text <- paste0("reading ", name, " runs code saved in the store (tar_format() or a content-addressed store). ",
                   "Ask the user whether they trust the store ", store, ". If they do, add trust=TRUE")
    stop(structure(class = c("needs_trust", "error", "condition"), list(message = text, call = NULL)))
  })
}

# The value of a target, or the error if it has none. Stops only if the user has to trust the store first.
value_or_error <- function(name) {
  value <- tryCatch(read_target(name), error = identity)
  if (inherits(value, "needs_trust")) stop(value)
  value
}

# Metadata of the builds so far: name, type and the given fields
read_meta <- function(...) {
  meta <- if (file.exists(file.path(store, "meta", "meta")))
    as.data.frame(targets::tar_meta(store = store, fields = tidyselect::any_of(c("name", "type", ...))))
  if (!any(meta$type %in% c("stem", "pattern"))) stop("nothing has been built in ", store, " yet", call. = FALSE)
  meta
}

# The graph of the pipeline script: targets, edges between them, and pattern and retrieval of each target
read_graph <- function() {
  net <- targets::tar_network(script = script, store = store, targets_only = TRUE, outdated = FALSE, reporter = "silent")
  plan <- as.data.frame(targets::tar_manifest(script = script, fields = c("name", "pattern", "retrieval"), drop_missing = FALSE))
  list(nodes = net$vertices$name, edges = net$edges, plan = plan)
}

# Names in a pattern, such as map(x, y)
names_in <- function(pattern) if (is.na(pattern)) character(0) else all.vars(str2lang(pattern))

# One row per reader of a target, with the number of times it reads the value: once, or once per branch for a pattern.
# A pattern that maps over a target without branches reads it once: the main process does it and hands out the pieces,
# unless the pattern has retrieval = "worker". Of a target with branches, it reads each branch once.
# in_main: with crew, the main process does the reading and sends the value to the workers. That is the default for
# a pattern that maps over any target without branches, also for the other inputs of its branches.
reads <- function(meta, graph) {
  edges <- graph$edges
  plan <- graph$plan
  branches <- stats::setNames(ifelse(meta$type == "pattern", lengths(meta$children), 1L), meta$name)
  type <- stats::setNames(meta$type, meta$name)
  over <- lapply(plan$pattern, names_in)
  in_main <- plan$retrieval == "main" | (plan$retrieval == "auto" & vapply(over, \(o) any(type[o] %in% "stem"), NA))
  i <- match(edges$to, plan$name)
  maps <- vapply(seq_along(i), \(k) edges$from[k] %in% over[[i[k]]], NA)
  to <- unname(branches[edges$to])
  to[is.na(to)] <- 1
  from <- unname(branches[edges$from])
  piecewise <- maps & type[edges$from] %in% "pattern" & !is.na(from)
  once <- maps & type[edges$from] %in% "stem" & in_main[i]
  data.frame(from = edges$from, to = edges$to, loads = ifelse(piecewise, to / from, ifelse(once, 1, to)), in_main = in_main[i])
}

# Seconds that each target of the last build spent outside its command (load inputs, save, overhead): the time from
# one time stamp to the next minus the seconds of the command. The first target has no earlier time stamp and counts
# as 0. NULL if that cannot be told: targets ran at the same time, some failed or were cancelled (they leave no time
# stamp), or fewer than two were built.
outside_commands <- function(meta) {
  process <- tryCatch(targets::tar_process(store = store), error = function(e) NULL)
  if (is.null(process)) return(NULL)
  started <- as.numeric(as.POSIXct(process$value[process$name == "created"], tz = "UTC"))
  progress <- targets::tar_progress(store = store)
  if (any(progress$progress %in% c("errored", "canceled"))) return(NULL)
  built <- progress$name[progress$progress == "completed"]
  # a file target has the time stamp of its file, which can be older than the build
  b <- meta[meta$name %in% built & meta$type != "pattern" & !is.na(meta$time) & as.numeric(meta$time) >= started, ]
  b <- b[order(b$time), ]
  if (nrow(b) < 2) return(NULL)
  gap <- c(0, as.numeric(diff(b$time), units = "secs") - b$seconds[-1])
  if (-sum(gap[gap < 0]) > 0.05 * sum(b$seconds)) return(NULL)
  data.frame(name = b$name, target = ifelse(b$type == "branch", b$parent, b$name), seconds = b$seconds, outside = pmax(gap, 0))
}
no_outside <- "the last build ran targets in parallel, built fewer than two, or had failed or cancelled ones"

# Free memory in bytes: of the machine, or of the container if that allows less
free_memory <- function() {
  number <- \(file) if (file.exists(file)) suppressWarnings(as.numeric(readLines(file, n = 1, warn = FALSE)))
  container <- c(number("/sys/fs/cgroup/memory.max") - number("/sys/fs/cgroup/memory.current"))
  min(if (requireNamespace("ps", quietly = TRUE)) ps::ps_system_memory()$avail, container, Inf, na.rm = TRUE)
}

# Functions below need the project's functions in the global environment: targets::tar_load_globals(globalenv())

# All code a target runs: its command, the project functions it reaches and the text constants they use. This includes
# functions kept in lists and environments, as by purrr::possibly(), memoise() and R6 classes. Of a function that
# belongs to a package it gives only the name.
code_of <- function(command) {
  out <- list(str2expression(command))
  todo <- all.names(out[[1]])
  seen <- character(0)
  new <- function(id) if (id %in% seen) FALSE else { seen <<- c(seen, id); TRUE }
  add <- function(code) {
    out[[length(out) + 1]] <<- code
    todo <<- c(todo, setdiff(all.names(code), ""))
    walk(code, \(x) if (is.function(x)) follow(x)) # one that is part of the code, as with purrr::partial()
  }
  inside <- function(env) {
    if (nzchar(environmentName(env)) || !new(rlang::obj_address(env))) return() # the global one, packages, seen before
    for (name in setdiff(ls(env, all.names = TRUE), "..."))
      follow(if (bindingIsActive(name, env)) activeBindingFunction(name, env) else get0(name, env, inherits = FALSE))
    inside(parent.env(env))
  }
  follow <- function(x) {
    if (is.character(x)) add(x)
    if (is.environment(x)) inside(x)
    if (is.list(x) && !is.data.frame(x)) for (i in seq_along(x)) if (!identical(x[[i]], quote(expr = ))) follow(x[[i]])
    if (!is.function(x) || is.primitive(x)) return()
    env <- environment(x)
    if (isNamespace(env)) {
      name <- Filter(\(n) identical(get0(n, env, inherits = FALSE), x), ls(env, all.names = TRUE))
      if (length(name)) add(as.name(name[[1]]))
    } else if (new(rlang::obj_address(x))) {
      add(as.call(c(quote(`{`), body(x), as.list(formals(x)))))
      inside(env)
    }
  }
  while (length(todo)) {
    name <- todo[[1]]
    todo <- todo[-1]
    if (new(paste("name", name)) && exists(name, globalenv(), inherits = FALSE)) follow(get(name, globalenv()))
  }
  out
}
# Calls f on every part of an expression
walk <- function(x, f) {
  f(x)
  if (is.call(x) || is.expression(x) || is.pairlist(x)) for (i in seq_along(x)) if (!identical(x[[i]], quote(expr = ))) walk(x[[i]], f)
}
# Name of the function in a call, without its package or object: f(x), pkg::f(x) and object$f(x) give "f"
called <- function(call) {
  f <- call[[1]]
  if (is.call(f) && length(f) == 3 && as.character(f[[1]])[1] %in% c("::", ":::", "$", "@")) f <- f[[3]]
  if (is.name(f) || is.character(f)) as.character(f) else ""
}
