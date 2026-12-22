# Plots with many points: time to draw a scatter plot to a PNG file as it is, and with three ways of drawing less.
# All but the first change the picture: "identical" compares the sizes of the files.
# Run from bench/: Rscript run_capped.R storage/s8_plots.R
# Results: storage/results/plots.csv
source("_common.R")
if (!requireNamespace("ggplot2", quietly = TRUE)) { message("ggplot2 not installed: nothing to do"); quit(save = "no") }
library(ggplot2)
N <- 5e5L
set.seed(1)
d <- data.frame(x = rnorm(N)); d$y <- d$x + rnorm(N)
png_of <- function(p) function() {
  f <- tempfile(fileext = ".png"); on.exit(unlink(f))
  suppressMessages(ggsave(f, p, width = 6, height = 4, dpi = 150))
  file.size(f)
}
base <- ggplot(d, aes(x, y))
time_methods("storage", "scatter plot of 500,000 points to a PNG file", N, list(
  "geom_point()" = png_of(base + geom_point()),
  "geom_point(shape = \".\")" = png_of(base + geom_point(shape = ".")),
  "geom_bin2d(bins = 200)" = png_of(base + geom_bin2d(bins = 200)),
  "geom_point() on a sample of 20,000" = png_of(ggplot(d[sample(N, 2e4), ], aes(x, y)) + geom_point())
), "storage/results/plots.csv", "ggplot2", reps = 3L, slow_s = 6, notes = "a different picture, not the same one drawn faster")
