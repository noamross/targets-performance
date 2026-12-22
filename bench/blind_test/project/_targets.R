library(targets)
library(tarchetypes)
tar_source()
nproc <- as.integer(Sys.getenv("NPROC", "1"))
tar_option_set(
  packages = c("dplyr", "tidyr", "ggplot2", "lubridate", "mgcv"),
  controller = if (nproc > 1) crew::crew_controller_local(workers = nproc, seconds_idle = 60)
)
list(
  tar_target(trips_csv, "data/trips.csv", format = "file"),
  tar_target(trips, clean_trips(trips_csv)),
  tar_target(daily_counts, count_daily(trips)),
  tar_target(fare_by_zone, summarise_fares(trips)),
  tar_target(night_share, night_trip_share(trips)),
  tar_target(driver_stats, summarise_drivers(trips)),
  tar_target(gate_mentions, count_gates(trips)),
  tar_target(tip_model, fit_tip_model(trips)),
  tar_target(trips_2023, filter(trips, year == 2023)),
  tar_target(trips_2024, filter(trips, year == 2024)),
  tar_target(growth, compare_years(trips_2023, trips_2024)),
  tar_target(zones, sort(unique(trips$zone))),
  tar_target(zone_trips, filter(trips, zone == zones), pattern = map(zones)),
  tar_target(zone_profile, profile_zone(zone_trips), pattern = map(zone_trips)),
  tar_target(driver_totals, driver_totals_sql(trips)),
  tar_target(driver_rank, rank_drivers(driver_totals)),
  tar_target(demand_smooth, fit_demand(daily_counts, trips)),
  tar_target(fare_plot, plot_fares(trips)),
  tar_target(tip_predictions, predict_tips(tip_model, fare_by_zone))
)
