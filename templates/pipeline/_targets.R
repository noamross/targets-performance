library(targets)
library(tarchetypes)

workers <- as.integer(Sys.getenv("NPROC", "1"))
tar_option_set(
  packages = "dplyr",
  controller = if (workers > 1) {
    crew::crew_controller_local(workers = workers, seconds_idle = 10)
  }
)
tar_source()

tar_assign({
  penguins <- clean_penguins(datasets::penguins) |> tar_target()
  species <- unique(penguins$species) |> tar_target()
  slopes <- fit_slope(penguins, species) |> tar_target(pattern = map(species))
  slopes_file <- write_parquet_file(slopes, "output/slopes.parquet") |>
    tar_file()
  report <- tar_quarto(path = "report.qmd")
})
