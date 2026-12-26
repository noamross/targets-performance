species_names <- levels(datasets::penguins$species)

# Grams of body mass for each millimetre of flipper length in one species
flipper_slope <- function(species) {
  species <- match.arg(species, species_names)
  birds <- datasets::penguins[datasets::penguins$species == species, ]
  fit <- lm(body_mass ~ flipper_len, birds)
  list(species = species, grams_per_mm = round(coef(fit)[["flipper_len"]], 1))
}
