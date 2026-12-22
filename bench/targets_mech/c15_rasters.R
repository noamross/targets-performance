# One big raster, 8 readers that each need 1/8 of its rows: how should it be stored?
# Run from bench/: Rscript run_capped.R targets_mech/c15_rasters.R
# Tasks (results/c15_rasters.csv, wall_s of one tar_make()): build the raster and the readers, then rebuild after
# editing every reader. The raster has 2,000 x 2,000 cells and 4 layers, about 130 MB in memory. All layouts must
# give the same values.
source("targets_mech/_tm.R")
if (!requireNamespace("terra", quietly = TRUE)) { message("terra not installed: skipped"); quit(save = "no") }
OUT <- "targets_mech/results/c15_rasters.csv"; CELLS <- 2000^2 * 4; K <- 8L
helpers <- sprintf('
make_rast <- function() { set.seed(1); terra::rast(array(round(runif(%.0f) * 1000), c(2000, 2000, 4))) }
write_tif <- function(r, f) { terra::writeRaster(r, f, overwrite = TRUE, datatype = "FLT4S"); f }
use <- function(r, k) { rows <- 2000 / %d; w <- terra::values(r, row = (k - 1) * rows + 1, nrows = rows); spin(0.2); sum(w) }
', CELLS, K)
readers <- function(expr, opts = "") sprintf('lapply(1:%d, function(i) tar_target_raw(paste0("c", i), substitute(%s, list(K = i))%s))', K, expr, opts)
geo <- requireNamespace("geotargets", quietly = TRUE)
rast_target <- 'geotargets::tar_terra_rast(big, make_rast(), datatype = "FLT4S")'
layouts <- list(
  "terra::wrap(), stored as qs" = sprintf('c(list(tar_target(big, terra::wrap(make_rast()), format = "qs")), %s)', readers("use(terra::unwrap(big), K)")),
  "geotargets::tar_terra_rast()" = if (geo) sprintf("c(list(%s), %s)", rast_target, readers("use(big, K)")),
  "geotargets::tar_terra_rast(), retrieval = \"main\"" = if (geo) sprintf("c(list(%s), %s)", rast_target, readers("use(big, K)", ', retrieval = "main"')),
  "GeoTIFF as a file target" = sprintf('c(list(tar_target(big, write_tif(make_rast(), "big.tif"), format = "file")), %s)', readers("use(terra::rast(big), K)")))
between <- 'res$val[[k]] <- vapply(paste0("c", 1:8), function(x) tar_read_raw(x), 0); tar_invalidate(tidyselect::matches("^c[0-9]"))'
ref <- NULL
for (l in names(layouts)) {
  if (is.null(layouts[[l]])) { message("skipping ", l, ": geotargets not installed"); next }
  if (!tm_fits(130 * (3 + 2 * NP3), l)) next
  message(l)
  r <- tryCatch(tm_run("c15", paste(tm_prelude(NP3), helpers, layouts[[l]], sep = "\n"), makes = 2, between = between,
    after = 'res$val[[2]] <- vapply(paste0("c", 1:8), function(x) tar_read_raw(x), 0); res$mb <- sum(file.size(c(list.files("_targets/objects", "^big$", full.names = TRUE), list.files(".", "^big.tif$")))) / 1e6'),
    error = function(e) { message("  failed: ", conditionMessage(e)); NULL })
  if (is.null(r)) next
  if (!isTRUE(r$capped)) {
    if (is.null(ref)) ref <- r$val[[1]]
    if (!isTRUE(all.equal(ref, r$val[[1]])) || !isTRUE(all.equal(ref, r$val[[2]]))) { message("  values differ, row not stored"); next }
  }
  peaks <- if (isTRUE(r$capped)) rep(r$peak_rss_mb, 2) else r$peak_by_make
  tm_save(do.call(rbind, lapply(1:2, function(k) { r$peak_rss_mb <- peaks[k]
    tm_row(c("build everything", "after editing every reader")[k], CELLS, l, r, k, notes = sprintf("%d workers; 8 readers with 0.2 s of work each; stored file %.0f MB", NP3, if (is.null(r$mb)) NA else r$mb)) })), OUT)
}
