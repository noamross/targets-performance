# How fast body mass rises with flipper length in one species of penguin
slope <- function(species) {
  fit <- lm(body_mass ~ flipper_len, datasets::penguins[datasets::penguins$species == species, ])
  list(species = species, n = nobs(fit), grams_per_mm = round(coef(fit)[["flipper_len"]], 1))
}
