# Which big targets are read only in part, and which targets only cut a slice out of a big one?
# Usage (from the project root):
#   Rscript tar_partial.R [script=] [store=] [min_mb=50] [min_readers=2] [names=a,b] [trust=FALSE]
#   script and store default to the project's settings (_targets.yaml, else _targets.R and _targets).
#   min_mb is the size in memory. min_readers counts each branch of a pattern. names= looks at these targets only,
#   whatever their size.
#   trust=TRUE also reads tar_format() targets. That runs code saved in the store: ask the user first.
# For each big target: one timed read, then each direct reader with the columns it names (in its command and in the
# project functions it reaches), their share of the object, and any row filter. Then slice targets: readers whose
# value is nothing but rows and columns of the big target.
# "?" = the columns cannot be told from the code (none named, only the unwanted ones named, `~ .`, .SD, names(),
# everything(), reshaping or joining the whole table, ...); counted as all. The other counts can be too high (a word that equals a column name) or too low (columns named only in another
# target or in a package). Read the functions before you act on a line.
# Runs the pipeline script to get its functions; reads each big target once and one value of each reader. Builds and
# writes nothing. MB = bytes / 1e6.

local({ # keeps the helpers apart from the project's functions, which are loaded into the global environment
  here <- dirname(gsub("~+~", " ", sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)[1]), fixed = TRUE))
  source(file.path(here, "_common.R"), local = TRUE)
  check_options("min_mb", "min_readers", "names")
  min_mb <- as.numeric(kv("min_mb", "50"))
  min_readers <- as.integer(kv("min_readers", "2"))
  only <- strsplit(kv("names", ""), ",")[[1]]

  meta <- read_meta("format", "bytes", "seconds", "children")
  rownames(meta) <- meta$name
  suppressWarnings(suppressMessages(targets::tar_load_globals(envir = globalenv(), script = script)))
  man <- targets::tar_manifest(script = script, fields = c("name", "command"))
  edges <- reads(meta, read_graph())
  readers_of <- split(edges, edges$from)
  n_readers <- function(names) vapply(names, \(t) sum(edges$from == t), 0L)
  n_loads <- function(names) vapply(names, \(t) sum(edges$loads[edges$from == t]), 0)
  mb <- function(b) sprintf("%.0f", b / 1e6)
  available <- free_memory()

  # Names and text in the code, split into words
  words <- function(code) {
    w <- character(0)
    for (e in code) walk(e, function(x) {
      if (is.name(x)) w <<- c(w, as.character(x))
      if (is.character(x)) w <<- c(w, unlist(strsplit(x, "[^[:alnum:]_.]+")))
    })
    unique(w)
  }
  # Conditions on columns in filter(), subset() and x[i], and SQL with a WHERE
  row_filters <- function(code, cols) {
    found <- character(0)
    compares <- c("==", "%in%", "<", ">", "<=", ">=", "between")
    look <- function(x) {
      if (is.character(x) && any(grepl("\\bWHERE\\b|(?i)\\bselect\\b.*\\bwhere\\b", x, perl = TRUE))) found <<- c(found, "SQL WHERE")
      if (!is.call(x)) return()
      fn <- called(x)
      conditions <- if (fn %in% c("filter", "subset")) as.list(x)[-1] else
        if (fn == "[" && length(x) >= 3 && !identical(x[[3]], quote(expr = ))) list(x[[3]])
      for (a in conditions) if (is.call(a) && any(all.vars(a) %in% cols) && any(all.names(a) %in% compares)) {
        text <- gsub("[[:alnum:]_.]+[$]", "", paste(deparse(a), collapse = " ")) # x$year == 2024 reads year == 2024
        found <<- c(found, if (nchar(text) > 60) paste0(substr(text, 1, 57), "...") else text)
      }
    }
    for (e in code) walk(e, look)
    unique(found)
  }
  # `y ~ .` or a dot that stands for the whole table; not data.table's .()
  uses_dot <- function(code) {
    found <- FALSE
    for (e in code) walk(e, \(x) if (is.call(x)) for (k in seq_along(x)[-1]) if (identical(x[[k]], quote(.))) found <<- TRUE)
    found
  }
  # Columns that the code only names to drop them: select(-id), subset(select = -id), d[, !"id"], d$id <- NULL
  drops <- function(code, cols) {
    found <- FALSE
    here <- function(x) {
      hit <- FALSE
      walk(x, \(y) if ((is.name(y) || is.character(y)) && any(as.character(y) %in% cols)) hit <<- TRUE)
      hit
    }
    look <- function(x) {
      if (!is.call(x)) return()
      fn <- called(x)
      part <- as.list(x)[-1]
      if (fn %in% c("<-", "=") && is.null(x[[3]]) && here(x[[2]])) found <<- TRUE
      if (any(names(part) %in% cols & vapply(part, is.null, NA))) found <<- TRUE # mutate(id = NULL)
      chosen <- if (fn == "subset") part["select"] else if (fn == "[") part[3] else if (fn %in% c("select", "pivot_longer", "gather")) part
      for (a in Filter(is.call, chosen)) walk(a, \(y) if (is.call(y) && length(y) == 2 && called(y) %in% c("-", "!") && here(y[[2]])) found <<- TRUE)
    }
    for (e in code) walk(e, look)
    found
  }
  # A value that takes some rows of the big table as they are. Checks up to 1,000 values of each column.
  is_slice <- function(value, big) {
    if (!is.data.frame(value) || ncol(value) < 2 || nrow(value) <= 1000 || !all(names(value) %in% c(names(big), "tar_group"))) return(FALSE)
    for (col in setdiff(names(value), "tar_group")) {
      some <- unique(utils::head(value[[col]], 1000))
      if (!all(some %in% big[[col]][big[[col]] %in% some])) return(FALSE)
    }
    TRUE
  }
  reshapes <- c("pivot_longer", "pivot_wider", "gather", "spread", "melt", "dcast", "stack", "reshape")
  joins <- c("merge", "join", "left_join", "right_join", "inner_join", "full_join")
  picks <- c("select", "transmute", "subset", "summarise", "summarize", "reframe", "count", "[")
  all_columns <- c("names", "colnames", "everything", "across", "where", "starts_with", "ends_with", "contains", "matches", "ncol",
                   "last_col", ".SD", "as.matrix", "data.matrix")

  # What one reader uses of the table `big`, the value of the target `parent`, with columns of the sizes `col_bytes`
  use_of <- function(reader, parent, big, col_bytes) {
    cols <- names(col_bytes)
    code <- code_of(man$command[man$name == reader])
    w <- words(code)
    used <- intersect(cols, w)
    row <- meta[reader, ]
    pieces <- if (row$type %in% "pattern") row$children[[1]] else reader
    value <- if (!row$format %in% c("file", "url") && isTRUE(row$bytes / length(pieces) * 10 < available))
      tryCatch(read_target(pieces[[1]]), error = \(e) NULL)
    used <- intersect(cols, c(used, if (is.data.frame(value)) names(value) else if (is.matrix(value)) colnames(value) else
      if (is.list(value) && length(value) && is.data.frame(value[[1]])) names(value[[1]])))
    slice <- is_slice(value, big)
    all <- !slice && (!length(used) || any(c(all_columns, reshapes) %in% w) || uses_dot(code) || drops(code, cols) ||
                        (any(joins %in% w) && !any(picks %in% unlist(lapply(code, all.names)))))
    list(
      row = data.frame(
        reader = reader, loads = readers_of[[parent]]$loads[readers_of[[parent]]$to == reader],
        columns = if (all) "?" else sprintf("%d/%d", length(used), length(cols)),
        pct_of_object = if (all) 100 else round(100 * sum(col_bytes[used]) / sum(col_bytes)),
        row_filter = paste(utils::head(row_filters(code, cols), 2), collapse = "; "), names = paste(utils::head(used, 6), collapse = ",")),
      slice = if (slice) sprintf("  %s <- %s: %d of %d columns, %s MB in %d piece(s), %d readers%s", reader, parent, length(used), length(cols),
                                 mb(row$bytes), length(pieces), n_readers(reader),
                                 if (length(pieces) > 1 && row$bytes > meta[parent, "bytes"] / 2) "; stores the table a second time" else ""))
  }

  unknown <- setdiff(only, meta$name)
  if (length(unknown)) stop("not in the store: ", paste(unknown, collapse = ", "))
  # Bytes on disk understate tables with much text: read candidates from a tenth of min_mb, then check the size in memory.
  big <- if (length(only)) meta[only, ] else
    meta[meta$type == "stem" & !is.na(meta$bytes) & meta$bytes / 1e6 >= min_mb / 10 & !meta$format %in% c("file", "url"), ]
  if (!length(only)) big <- big[n_loads(big$name) >= min_readers, ]
  shown <- 0
  slices <- character(0)
  for (parent in big$name[order(-big$bytes)]) {
    if (!length(only) && meta[parent, "bytes"] * 10 > available) {
      cat("\n", parent, ": not read, may not fit in the available memory\n", sep = "")
      next
    }
    read_s <- system.time(x <- tryCatch(read_target(parent), error = identity))[["elapsed"]]
    if (inherits(x, "error")) {
      cat("\n", parent, ": not read. ", conditionMessage(x), "\n", sep = "")
      next
    }
    size <- as.numeric(utils::object.size(x))
    if (size / 1e6 < min_mb && !length(only)) next
    shown <- shown + 1
    rd <- readers_of[[parent]]
    if (is.null(rd)) { cat("\n", parent, ": no target reads it\n", sep = ""); next }
    total <- sum(rd$loads) * read_s
    cat(sprintf("\n%s: %s, %s MB on disk, %s MB in memory, %.2f s per read, %d readers, %d loads (%.0f s if each reads it all)\n",
                parent, class(x)[1], mb(meta[parent, "bytes"]), mb(size), read_s, nrow(rd), sum(rd$loads), total))
    if (!is.data.frame(x)) {
      cat("  not a data frame, so no parquet. Options: store its parts as separate targets, mori::share(), readers in the main process.\n")
      next
    }
    col_bytes <- vapply(x, \(v) as.numeric(utils::object.size(v)), 0)
    use <- lapply(rd$to, use_of, parent = parent, big = x, col_bytes = col_bytes)
    rm(x)
    slices <- c(slices, unlist(lapply(use, `[[`, "slice")))
    use <- do.call(rbind, lapply(use, `[[`, "row"))
    print(use[order(-use$loads, use$pct_of_object), ], row.names = FALSE, right = FALSE)
    shipped <- rd$to[rd$in_main & rd$loads > 1] # its branches map over something else and filter this table inside
    if (length(shipped)) cat("  with crew, the main process reads the whole table once per branch and sends it to the worker for: ", paste(shipped, collapse = ", "),
                             "\n  read the part from parquet in the branch, or set retrieval = \"worker\" on that target\n", sep = "")
    part <- use$pct_of_object <= 50 | nzchar(use$row_filter)
    left <- sum(use$loads * read_s * ifelse(nzchar(use$row_filter), pmin(use$pct_of_object, 50), use$pct_of_object) / 100)
    cat(if (total < 1 && size < 5e8) "  -> little reading in total: leave it, unless workers run out of memory\n"
        else if (sum(use$loads[part]) >= sum(use$loads) / 2) sprintf("  -> %d of %d readers use a part: one parquet file target, read by column and row. Reading: about %.0f s now, %.0f s or less then\n",
                                                                     sum(part), nrow(use), total, left)
        else "  -> the readers use most of it: parquet will not help. mori if they run in parallel on one machine, else readers in the main process\n")
  }
  if (!shown) cat("no target of at least ", min_mb, " MB in memory that is read ", min_readers, " times or more\n", sep = "")
  patterns <- meta[meta$type == "pattern" & !is.na(meta$bytes) & meta$bytes / 1e6 >= min_mb / 10, ]
  patterns <- patterns[n_readers(patterns$name) >= min_readers, ]
  if (nrow(patterns) && !length(only)) cat("\nnot looked at, made of branches: ",
    paste(sprintf("%s (%s MB on disk, %d readers)", patterns$name, mb(patterns$bytes), n_readers(patterns$name)), collapse = ", "), "\n", sep = "")
  if (length(slices)) cat("\nslice targets (rows and columns of one big target):\n", paste0(slices, "\n"),
    "  A partial read can replace them. Keep a slice if its parent often reruns without changing it: the slice stops the rerun from spreading.\n", sep = "")
  cat("Which layout fits: references/shared-inputs.md\n")
})
