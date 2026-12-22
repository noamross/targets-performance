clean_trips <- function(path) {
  raw <- read.csv(path)
  raw |>
    mutate(
      pickup = ymd_hms(pickup),
      date = as.Date(format(pickup, "%Y-%m-%d")),
      year = year(pickup),
      hour = hour(pickup)
    ) |>
    filter(distance > 0, fare > 0)
}
