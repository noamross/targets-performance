fit_tip_model <- function(trips) {
  d <- trips |> filter(payment == "card")
  lm(tip ~ fare + distance + passengers, data = d)
}
predict_tips <- function(model, fare_by_zone) {
  predict(model, newdata = fare_by_zone |> mutate(passengers = 1))
}
fit_demand <- function(daily_counts, trips) {
  s <- trips[sample(nrow(trips), 12000), c("hour", "distance", "fare")]
  m <- gam(fare ~ s(hour) + s(distance, k = 20), data = s, method = "REML")
  list(daily = daily_counts, smooth = predict(m, data.frame(hour = 0:23, distance = 2)))
}
plot_fares <- function(trips) {
  ggplot(trips |> filter(distance < 20), aes(distance, fare)) + geom_point(alpha = 0.1) + facet_wrap(~zone)
}
