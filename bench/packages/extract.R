# Collect help-page examples of the matrix packages, to run the same code in every environment.
# Usage: Rscript extract.R <out.rds> [topics per package, default 8]
# The file is a named list: package -> topic -> code. "Don't run" and "don't test" parts are left out.
args <- commandArgs(TRUE)
n_topics <- if (length(args) > 1) as.integer(args[[2]]) else 8
packages <- intersect(readLines("bench/install/sets/matrix.txt"), rownames(installed.packages()))

examples_of <- function(package) {
  db <- tryCatch(tools::Rd_db(package), error = \(e) list())
  code <- lapply(db, \(rd) {
    f <- tempfile()
    tools::Rd2ex(rd, f, commentDontrun = TRUE, commentDonttest = TRUE)
    if (!file.exists(f)) return(NULL)
    lines <- readLines(f, warn = FALSE)
    body <- lines[-seq_len(max(grep("^### \\*\\* Examples", lines), 0))]
    runs <- grepl("^\\s*[^#[:space:]]", body)
    if (sum(runs) < 2) return(NULL) # nothing left but a library() call
    paste(body, collapse = "\n")
  })
  code <- code[!vapply(code, is.null, TRUE)]
  names(code) <- sub("\\.Rd$", "", names(code))
  # Spread the choice over the alphabet, so that it is not all from one corner of the package.
  code[unique(round(seq(1, length(code), length.out = min(n_topics, length(code)))))]
}
examples <- parallel::mclapply(setNames(packages, packages), examples_of, mc.cores = parallel::detectCores())
saveRDS(examples, args[[1]])
cat(length(examples), "packages,", sum(lengths(examples)), "examples,", sum(lengths(examples) == 0), "packages without any\n")
