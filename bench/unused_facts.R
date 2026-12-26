# List recorded facts and values that no reference, site page or report uses. Every new one should end up applied
# (cited on a page), rejected or open; this finds the ones that were recorded and then forgotten.
# Usage (from bench/): Rscript unused_facts.R [since=YYYY-MM-DD]
# Prints counts per file; with since= also lists the unused rows retrieved on or after that date.

since <- sub("^since=", "", grep("^since=", commandArgs(trailingOnly = TRUE), value = TRUE))
pages <- unlist(lapply(c("../references", "site", "../site", "runners"), list.files, pattern = "\\.(qmd|R|csv)$", full.names = TRUE))
words <- unique(unlist(strsplit(unlist(lapply(pages, readLines, warn = FALSE)), "[^A-Za-z0-9_.-]+")))
rows <- lapply(Sys.glob("../data/sources/*_*.csv"), function(file) {
  d <- utils::read.csv(file, colClasses = "character")
  text <- if ("claim" %in% names(d)) d$claim else paste(d$value, d$unit, d$notes)
  data.frame(file = basename(file), key = d$key, retrieved = d$retrieved, text = text, used = d$key %in% words)
})
rows <- do.call(rbind, rows)
counts <- stats::aggregate(cbind(rows = 1, used = rows$used) ~ file, rows, sum)
counts$unused <- counts$rows - counts$used
print(counts, row.names = FALSE)
if (length(since)) {
  recent <- rows[!rows$used & rows$retrieved >= since, ]
  cat("\n", nrow(recent), " unused rows retrieved since ", since, "\n", sep = "")
  if (nrow(recent)) cat(sprintf("- %s (%s, %s): %s\n", recent$key, recent$file, recent$retrieved, substr(recent$text, 1, 160)), sep = "")
}
