# Render the results site from the CI results stored in git, without a checkout of their branch.
# Usage (from the repo root; the project library that R uses in bench/ may lack knitr and rmarkdown): Rscript bench/render_site.R [ref=origin/bench-results]
# Reads the local copy of the branch (`git fetch origin` or ci_results.R updates it). Writes bench/site/_site/.
ref <- sub("^ref=", "", grep("^ref=", commandArgs(trailingOnly = TRUE), value = TRUE))
if (!length(ref)) ref <- "origin/bench-results"
root <- processx::run("git", c("rev-parse", "--show-toplevel"))$stdout |> trimws()
results <- tempfile("bench-results-"); dir.create(results); tar <- paste0(results, ".tar")
invisible(processx::run("git", c("archive", "--format=tar", "-o", tar, ref), wd = root))
utils::untar(tar, exdir = results)
flags <- file.path(root, "bench", "ci-results", "flags.csv")
run <- processx::run("quarto", c("render", file.path("bench", "site")), wd = root, error_on_status = FALSE, stderr_to_stdout = TRUE,
  env = c("current", BENCH_RESULTS = results, CI_FLAGS = if (file.exists(flags)) flags else ""))
unlink(c(results, tar), recursive = TRUE)
if (run$status) stop("render failed:\n", paste(utils::tail(strsplit(run$stdout, "\n")[[1]], 25), collapse = "\n"), call. = FALSE)
cat("rendered", file.path(root, "bench", "site", "_site", "index.html"), "\n")
