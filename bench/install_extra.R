# Install the packages in extra_packages.csv: experimental, large, or used by a few methods only.
# Scripts skip the methods of a missing package, so a failed build never stops the suite.
# Usage (from bench/): Rscript install_extra.R [topics=models,textfiles] [lib=.extralib] [dry=TRUE]   (dry: only list)
# Needs pak. Writes to `lib` (default: the first library path; _common.R also looks in .extralib).
args <- commandArgs(trailingOnly = TRUE)
kv <- function(key) sub("^[^=]+=", "", grep(paste0("^", key, "="), args, value = TRUE)[1])
d <- utils::read.csv("extra_packages.csv", stringsAsFactors = FALSE)
topics <- trimws(strsplit(kv("topics"), ",")[[1]])
if (!anyNA(topics)) d <- d[vapply(strsplit(d$topics, ";"), \(t) any(t %in% topics), NA), ]
lib <- kv("lib"); lib <- if (is.na(lib)) .libPaths()[1] else lib
missing <- d$package[!d$package %in% rownames(utils::installed.packages(c(.libPaths(), ".extralib")))]
cat(sprintf("%d extra packages: %s\nmissing here: %s\n", nrow(d), paste(d$package, collapse = " "), if (length(missing)) paste(missing, collapse = " ") else "none"))
if (!nrow(d) || identical(toupper(kv("dry")), "TRUE")) quit(save = "no")
dir.create(lib, showWarnings = FALSE, recursive = TRUE)
install <- function(ref) tryCatch({ pak::pkg_install(ref, lib = lib, ask = FALSE, upgrade = FALSE); "" }, error = function(e) gsub("\\s+", " ", conditionMessage(e)))
if (nzchar(install(d$ref))) for (i in seq_len(nrow(d))) { # one by one, so that one failure costs one package
  msg <- install(d$ref[i])
  if (nzchar(msg)) cat(sprintf("%s%s not installed: %s\n", if (nzchar(Sys.getenv("GITHUB_ACTIONS"))) "::warning::" else "", d$package[i], msg))
}
