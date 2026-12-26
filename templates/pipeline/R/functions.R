clean_penguins <- function(data) {
  data |>
    filter(!is.na(body_mass), !is.na(flipper_len)) |>
    mutate(species = as.character(species))
}

fit_slope <- function(data, name) {
  model <- lm(body_mass ~ flipper_len, data = filter(data, species == name))
  tibble(
    species = name,
    n = nobs(model),
    grams_per_mm = coef(model)[["flipper_len"]]
  )
}

write_parquet_file <- function(data, path) {
  dir.create(dirname(path), showWarnings = FALSE)
  nanoparquet::write_parquet(data, path)
  path
}
