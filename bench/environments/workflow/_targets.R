# A small but complete pipeline, to test a whole workflow in one environment:
# HTTPS fetch, Parquet (arrow, nanoparquet), DuckDB, branches on crew workers,
# mirai + mori and mizu inside targets, and reports from Quarto 1 or Quarto 2.
#   NPROC        crew workers; 1 or less runs in one process
#   WF_RENDERER  quarto, q2 or none
library(targets)
library(tarchetypes)

nproc <- as.integer(Sys.getenv("NPROC", "1"))
renderer <- match.arg(Sys.getenv("WF_RENDERER", "quarto"), c("quarto", "q2", "none"))
penguins_url <- paste0(
  "https://raw.githubusercontent.com/allisonhorst/palmerpenguins/",
  "main/inst/extdata/penguins.csv"
)

controller <- if (nproc > 1) crew::crew_controller_local(workers = nproc, seconds_idle = 30)
tar_option_set(packages = "dplyr", format = "qs", controller = controller)
tar_source()

data_targets <- tar_assign({
  penguins_csv <- fetch_file(penguins_url, "penguins.csv") |> tar_file()
  penguins_parquet <- csv_to_parquet(penguins_csv, "penguins.parquet") |> tar_file()
  species_summary <- summarise_species(penguins_parquet) |> tar_target(format = "parquet")
  species <- species_summary$species |> tar_target()
  species_fit <- fit_species(penguins_parquet, species) |> tar_target(pattern = map(species))
  boot_mirai <- bootstrap_mirai(penguins_parquet, reps = 200) |> tar_target()
  boot_mizu <- bootstrap_mizu(penguins_parquet, reps = 200) |> tar_target()
})

report_targets <- switch(renderer,
  none = list(),
  quarto = list(
    tar_quarto(report, "report.qmd", quiet = TRUE),
    tar_quarto_rep(
      species_report, "species.qmd", quiet = TRUE,
      execute_params = tibble::tibble(
        species = c("Adelie", "Gentoo", "Chinstrap"),
        output_file = paste0(species, ".html")
      )
    )
  ),
  # q2 has no `inspect`, which tar_quarto() needs, so render through file targets
  # and take the report's dependencies from its tar_load()/tar_read() calls.
  q2 = list(
    tar_target_raw("report", format = "file", command = bquote({
      .(tar_knitr_deps_expr("report.qmd"))
      render_q2("report.qmd", "report.html")
    })),
    tar_target(
      species_report, format = "file", pattern = map(species),
      render_q2("species.qmd", paste0(species, ".html"), species = species)
    )
  )
)

list(data_targets, report_targets)
