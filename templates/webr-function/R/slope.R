# Gain in body mass per millimetre of flipper, for one species.
# `file` holds the request as JSON: {"species": "...", "label": "..."}.
answer <- function(file) {
  request <- jsonlite::read_json(file)
  one <- datasets::penguins |> subset(species == request$species)
  fit <- lm(body_mass ~ flipper_len, data = one)
  jsonlite::toJSON(
    list(
      species = request$species,
      n = nobs(fit),
      grams_per_mm = round(unname(coef(fit)[2]), 1),
      label = request$label
    ),
    auto_unbox = TRUE
  )
}
