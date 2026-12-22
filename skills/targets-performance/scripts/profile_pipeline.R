# Profile selected targets with Rprof, one profile file per target (and branch), on a copy of the store.
# Usage (from the project root):
#   Rscript profile_pipeline.R out=<new folder outside the project> [script=] [store=]
#                              [names=a,b | top=10] [run=FALSE] [memory=TRUE] [interval=0.02]
# script and store default to the project's settings (_targets.yaml, else _targets.R and _targets).
# Without run=TRUE it only lists what would run. With it, it RUNS the code of these targets, for real: a file that
# the code writes, or a table that it changes, is the real one. So read the code of the listed targets and get the
# user's approval before you add run=TRUE.
# How: copies the store to <out>/store, writes <out>/_targets_profile.R, which sources the project script and wraps
# the commands of the chosen targets with tarchetypes::tar_hook_outer(), then runs
# tar_make(names = <chosen>, shortcut = TRUE) on the copy. Only the chosen targets run, on the stored values of their
# inputs.
# Never profiled: file and URL targets, and targets stored outside the store of the project (repository =).
# Targets that look as if they write files, tables or to a server are listed and left out unless names= has them. The
# search knows the names of common functions; it does not see what functions of other packages do inside.
# Then summarise with: Rscript profile_summary.R <out>/profiles

local({ # keeps the helpers apart from the project's functions, which are loaded into the global environment
  here <- dirname(gsub("~+~", " ", sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)[1]), fixed = TRUE))
  source(file.path(here, "_common.R"), local = TRUE)
  check_options("out", "names", "top", "run", "memory", "interval")
  out <- kv("out")
  if (is.na(out)) stop("give out=<new folder outside the project>", call. = FALSE)
  script <- normalizePath(script)
  meta <- read_meta("format", "seconds")
  store <- normalizePath(store)
  top <- as.integer(kv("top", "10"))
  run <- toupper(kv("run", "FALSE")) == "TRUE"
  memory <- toupper(kv("memory", "TRUE")) == "TRUE"
  interval <- as.numeric(kv("interval", "0.02"))
  parent <- out
  while (!dir.exists(parent)) parent <- dirname(parent) # normalizePath() needs a folder that exists
  folder <- function(x) paste0(normalizePath(x, winslash = "/"), "/")
  if (startsWith(folder(parent), folder(getwd()))) stop("out= must be outside the project directory", call. = FALSE)
  # <out>/store and <out>/profiles are replaced, so they must be from an earlier run
  if (length(list.files(out, all.files = TRUE, no.. = TRUE)) && !file.exists(file.path(out, "_targets_profile.R")))
    stop("the folder ", out, " is not empty and not from an earlier run of this script; choose another one", call. = FALSE)

  # Functions that write. By a word in the name, as in write_csv, dbWriteTable, s3_put_object or drive_upload ...
  writing <- c("write", "fwrite", "save", "qsave", "ggsave", "gtsave", "upload", "delete", "insert", "put", "post", "patch", "publish",
               "deploy", "send", "mail", "trash", "push", "commit", "render", "knit", "export", "download", "unlink", "sink", "dump", "dput", "slackr")
  # ... or by the whole name
  writers <- paste0("^(", paste(
    "(file|dir|link|gs4|drive|sheet|range|object|bq_table|bq_dataset|s3)[._]?(copy|rename|remove|create|append|symlink|link|move|touch|update|cp|mv|rm|share|mkdir|clear|flood|add|sync)",
    "copy_object|s3(sync|save|save_image|saveRDS|write_using)|db(Append|Create|Remove)Table(Arrow)?|(update|create)_records?|air_update|compute_(parquet|csv)|req_method|req_body_.*",
    "RETRY|VERB|zip|unzip|tar|untar|png|jpeg|tiff|bmp|svg|pdf|cairo_pdf|postscript|agg_.*|multi_download|curl_fetch_disk",
    "system|system2|shell|shell[.]exec|pipe|process|run|run_bg|exec_(wait|background|internal)|source_python|py_run_.*",
    sep = "|"), ")$")
  is_writer <- function(names) {
    words <- strsplit(tolower(gsub("([a-z0-9])([A-Z])", "\\1_\\2", names)), "[._]+")
    vapply(words, \(w) any(w %in% writing), NA) | grepl(writers, names)
  }
  sql_write <- "(?is)^(with\\b.*\\b)?(insert\\s+(or\\s+\\w+\\s+)?into|update\\s+\\S+\\s+set|delete\\s+from|drop\\s|truncate\\s|alter\\s|merge\\s+into|load\\s+data|copy\\s.*\\sto\\s|export\\s+database|create\\s+(or\\s+replace\\s+)?(?!temp|secret)\\w+\\s)"
  sql_setting <- "(?is)^(set|reset|load|install|pragma|use|attach|detach|create\\s+(or\\s+replace\\s+)?(temp|temporary|secret))\\b"
  statements <- function(text) { s <- trimws(unlist(strsplit(text, ";", fixed = TRUE))); s[nzchar(s)] }
  writes_sql <- function(text) any(grepl(sql_write, statements(text), perl = TRUE))

  # What in the code of a target writes outside the store: names of functions, SQL, HTTP requests
  writes_outside <- function(target) {
    code <- code_of(man$command[man$name == target])
    passed <- text <- found <- character(0)
    functions <- as.character(Filter(is.name, code)) # functions of packages kept in lists or in other functions
    settings <- 0 # calls of dbExecute() that only change settings
    for (e in code) walk(e, function(x) {
      if (is.character(x)) text <<- c(text, x)
      if (!is.call(x)) return()
      f <- called(x)
      if (f %in% c("::", ":::")) f <- as.character(x[[3]])
      else if (is.call(x[[1]]) && called(x[[1]]) %in% c("::", ":::")) f <- "" # comes up again as pkg::f
      functions <<- c(functions, f)
      passed <<- c(passed, unlist(lapply(as.list(x)[-1], \(a) if (is.name(a)) as.character(a))))
      if (called(x) %in% c("dbExecute", "dbSendStatement")) {
        sql <- statements(unlist(Filter(is.character, as.list(x)[-1])))
        if (length(sql) && all(grepl(sql_setting, sql, perl = TRUE)) && !writes_sql(sql)) settings <<- settings + 1
      }
      if (called(x) == "cat" && "file" %in% names(x)) found <<- c(found, "cat(file=)")
      if (grepl("^(copy_to|compute|rows_.*)$", called(x)) && any(c("temporary", "in_place") %in% names(x))) found <<- c(found, called(x))
    })
    own <- Filter(\(f) is.function(get(f, globalenv())), ls(globalenv(), all.names = TRUE)) # their code is in `code`
    in_text <- unique(grep("^[[:alnum:]._]+$", text, value = TRUE)) # do.call("curl_upload", ...)
    passed <- setdiff(c(passed, in_text), c("", own))
    exports <- unlist(lapply(man$packages[[match(target, man$name)]], \(p) tryCatch(getNamespaceExports(p), error = \(e) NULL)))
    functions <- c(functions, Filter(\(f) f %in% exports || exists(f, mode = "function"), passed))
    if (sum(functions %in% c("dbExecute", "dbSendStatement")) > settings) found <- c(found, "dbExecute")
    functions <- setdiff(functions, c("", own, "rows_insert", "rows_delete"))
    unique(c(functions[is_writer(functions)], found, if (writes_sql(text)) "SQL that writes",
             grep("^(POST|PUT|PATCH|DELETE)\\b", text, value = TRUE)))
  }

  man <- targets::tar_manifest(script = script, fields = c("name", "format", "command", "repository", "packages"), drop_missing = FALSE)
  suppressWarnings(suppressMessages(targets::tar_load_globals(envir = globalenv(), script = script)))
  files <- man$name[man$format %in% c("file", "file_fast", "url", "aws_file")]
  elsewhere <- setdiff(man$name[!man$repository %in% "local"], files)
  named <- kv("names")
  candidates <- if (!is.na(named)) {
    strsplit(named, ",")[[1]]
  } else {
    stems <- meta[meta$type %in% c("stem", "pattern") & meta$name %in% man$name & !is.na(meta$seconds), ]
    stems$name[order(-stems$seconds)]
  }
  unknown <- setdiff(candidates, man$name)
  if (length(unknown)) stop("not in the pipeline: ", paste(unknown, collapse = ", "), call. = FALSE)
  if (!is.na(named) && any(candidates %in% files)) cat("not profiled, file or url: ", paste(intersect(candidates, files), collapse = ", "), "\n", sep = "")
  if (any(candidates %in% elsewhere)) cat("not profiled, outside the store of the project: ", paste(intersect(candidates, elsewhere), collapse = ", "),
    "\n  (the run would write to that repository; references/diagnose.md, \"Profile one function\", works for these)\n", sep = "")
  chosen <- character(0)
  outside <- character(0)
  for (target in setdiff(candidates, c(files, elsewhere))) {
    if (is.na(named) && length(chosen) == top) break
    calls <- writes_outside(target)
    if (length(calls)) outside <- c(outside, sprintf("  %s: %s", target, paste(calls, collapse = ", ")))
    if (!length(calls) || !is.na(named)) chosen <- c(chosen, target)
  }
  if (length(outside)) {
    cat(if (is.na(named)) "left out, may write outside the store (read the code; to profile one anyway, give it in names=):\n"
        else "WARNING: may write outside the store, and will run because names= has them:\n", paste0(outside, "\n"), sep = "")
  }
  if (!length(chosen)) stop("no targets to profile", call. = FALSE)
  est <- sum(meta$seconds[meta$name %in% chosen], na.rm = TRUE)
  secs <- function(x) if (x < 1) sprintf("%.0f ms", 1e3 * x) else sprintf("%.1f s", x)
  cat(sprintf("%s %d target%s, no others run: %s\ntheir commands took %s in the last build (expect a little more with profiling, plus loading and saving)\n",
              if (run) "profiling" else "would profile", length(chosen), if (length(chosen) == 1) "" else "s", paste(chosen, collapse = ", "), secs(est)))
  if (!run) {
    cat("no target has run. Read the code of these targets, ask the user, then add run=TRUE\n")
    quit(save = "no")
  }

  dir.create(out, recursive = TRUE, showWarnings = FALSE)
  out <- normalizePath(out)
  copy <- file.path(out, "store")
  prof_dir <- file.path(out, "profiles")
  unlink(c(copy, prof_dir), recursive = TRUE)
  dir.create(copy)
  dir.create(prof_dir)
  wrapper <- file.path(out, "_targets_profile.R")
  writeLines(c(
    "# Generated by profile_pipeline.R; safe to delete.",
    sprintf("pipeline <- source(%s, local = TRUE)$value", deparse(script)),
    "targets::tar_option_set(repository_meta = 'local') # the metadata of this run stays in the copy",
    "profile_target <- function(value, name = targets::tar_name(),",
    sprintf("                           dir = %s) {", deparse(prof_dir)),
    sprintf("  utils::Rprof(file.path(dir, paste0(name, '.Rprof')), interval = %s, memory.profiling = %s)", interval, memory),
    "  on.exit(utils::Rprof(NULL), add = TRUE)",
    "  value",
    "}",
    sprintf("tarchetypes::tar_hook_outer(pipeline, hook = profile_target(.x), names = tidyselect::any_of(%s))",
            paste(deparse(chosen), collapse = ""))
  ), wrapper)
  invisible(file.copy(list.files(store, full.names = TRUE, all.files = TRUE, no.. = TRUE), copy, recursive = TRUE))
  targets::tar_invalidate(tidyselect::any_of(chosen), store = copy) # so that they run whatever their cue says

  # tar_make() captures names= unevaluated, so splice the names in as a literal.
  # shortcut = TRUE: nothing upstream of them is checked or rebuilt.
  make <- bquote(targets::tar_make(script = .(wrapper), store = .(copy), names = tidyselect::any_of(.(chosen)), shortcut = TRUE))
  t <- system.time(eval(make))[["elapsed"]]
  profiles <- list.files(prof_dir)
  cat(sprintf("done in %s; %d profiles in %s\n", secs(t), length(profiles), prof_dir))
  silent <- chosen[!vapply(chosen, \(x) any(grepl(paste0("^", x, "(_[0-9a-f]{16})?\\.Rprof$"), profiles)), NA)]
  if (length(silent)) cat("no profile, so it did not run: ", paste(silent, collapse = ", "), "\n", sep = "")
  cat("next: Rscript profile_summary.R", prof_dir, "\n")
})
