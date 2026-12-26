# Does every quote in data/sources/ occur on the page that it comes from?
# Run in bench/runners/: Rscript check_sources.R    (reads the web, writes nothing)
library(dplyr)

# Pages split a sentence over tags and table cells, so compare letters and digits only.
plain <- function(x) {
  x |>
    gsub("<[^>]+>", " ", x = _) |>
    gsub("&(nbsp|#160|rsquo|lsquo|quot|ldquo|rdquo|#x27|#39);", " ", x = _) |>
    gsub("[`*\\\\]", "", x = _) |>
    gsub("[^[:alnum:]$%]+", " ", x = _) |>
    trimws() |>
    tolower()
}

rows <- c("values_runners.csv", "facts_runners.csv") |>
  lapply(\(file) {
    read.csv(file.path("../../data/sources", file), colClasses = "character")
  }) |>
  bind_rows() |>
  mutate(url = sub("#.*", "", source_url))

urls <- unique(rows$url)
responses <- urls |>
  lapply(\(url) {
    httr2::request(url) |>
      httr2::req_user_agent("Mozilla/5.0 (source check)") |>
      httr2::req_timeout(40) |>
      httr2::req_error(is_error = \(response) FALSE)
  }) |>
  httr2::req_perform_parallel(on_error = "continue", progress = FALSE)
text <- vapply(
  responses,
  \(response) {
    if (inherits(response, "error")) {
      ""
    } else {
      plain(rawToChar(response$body[response$body != 0]))
    }
  },
  ""
)

missing <- rows |>
  filter(
    !mapply(
      grepl,
      plain(quote_or_location),
      text[match(url, urls)],
      MoreArgs = list(fixed = TRUE)
    )
  )
cat(nrow(rows) - nrow(missing), "of", nrow(rows), "quotes found\n")
print(missing[c("key", "url", "quote_or_location")], right = FALSE)
