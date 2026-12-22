count_daily <- function(trips) {
  trips |> count(date, name = "n_trips")
}
summarise_fares <- function(trips) {
  trips |>
    group_by(zone) |>
    summarise(fare = mean(fare), distance = mean(distance), n = n())
}
night_trip_share <- function(trips) {
  night <- trips |> filter(hour >= 22 | hour < 5)
  night |> count(zone) |> mutate(share = n / sum(n))
}
summarise_drivers <- function(trips) {
  by_driver <- split(trips, trips$driver)
  do.call(rbind, lapply(by_driver, function(d) {
    data.frame(driver = d$driver[1], trips = nrow(d), fare = sum(d$fare), tip = median(d$tip))
  }))
}
count_gates <- function(trips) {
  gates <- sub(".*gate ([0-9]+),.*", "\\1", trips$notes)
  sort(table(gates), decreasing = TRUE)
}
compare_years <- function(a, b) {
  x <- a |> count(zone, name = "n_2023")
  y <- b |> count(zone, name = "n_2024")
  left_join(x, y, by = "zone") |> mutate(growth = n_2024 / n_2023 - 1)
}
profile_zone <- function(trips) {
  data.frame(zone = trips$zone[1], peak_hour = as.integer(names(which.max(table(trips$hour)))), mean_tip = mean(trips$tip))
}
driver_totals_sql <- function(trips) {
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  duckdb::duckdb_register(con, "trips", trips)
  DBI::dbGetQuery(con, "SELECT driver, sum(fare) AS fare, count(*) AS n FROM trips GROUP BY driver")
}
rank_drivers <- function(totals) {
  Sys.sleep(1)
  totals |> arrange(desc(fare)) |> head(100)
}
