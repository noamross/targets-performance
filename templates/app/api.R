source("R/functions.R")

bad_species <- function(res) {
  res$status <- 400
  list(error = paste("species must be one of", toString(species_names)))
}

#* @get /ping
#* @serializer unboxedJSON
function() list(ok = TRUE)

#* @get /slope
#* @serializer unboxedJSON
function(res, species = "") {
  if (!isTRUE(species %in% species_names)) {
    return(bad_species(res))
  }
  flipper_slope(species)
}

# Sys.sleep stands for slow work. A mirai worker does it, so that the server
# answers other requests meanwhile.
#* @get /slow
#* @serializer unboxedJSON
function(res, species = "") {
  if (!isTRUE(species %in% species_names)) {
    return(bad_species(res))
  }
  mirai::mirai(
    {
      Sys.sleep(3)
      flipper_slope(species)
    },
    flipper_slope = flipper_slope,
    species_names = species_names,
    species = species
  )
}
