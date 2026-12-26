library(targets)
tar_option_set(controller = crew::crew_controller_local(workers = 2, seconds_idle = 5))
list(
  tar_target(species, unique(as.character(iris$Species))),
  tar_target(fit, coef(lm(Sepal.Length ~ Petal.Length, iris[iris$Species == species, ])),
    pattern = map(species), iteration = "list"),
  tar_target(table, {
    nanoparquet::write_parquet(as.data.frame(do.call(rbind, fit)), "fits.parquet")
    "fits.parquet"
  }, format = "file")
)
