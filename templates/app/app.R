library(shiny)
source("R/functions.R")

describe <- function(x) {
  sprintf("%s: %.1f g per mm of flipper", x$species, x$grams_per_mm)
}

ui <- fluidPage(
  lang = "en",
  titlePanel("Penguins"),
  selectInput("species", "Species", species_names),
  textOutput("slope"),
  actionButton("go", "Run the slow task"),
  textOutput("slow")
)

server <- function(input, output, session) {
  # Sys.sleep stands for slow work
  task <- ExtendedTask$new(\(species) {
    mirai::mirai(
      {
        Sys.sleep(3)
        flipper_slope(species)
      },
      flipper_slope = flipper_slope,
      species_names = species_names,
      species = species
    )
  })
  observeEvent(input$go, task$invoke(input$species))
  output$slope <- renderText(describe(flipper_slope(input$species)))
  output$slow <- renderText(describe(task$result()))
}

shinyApp(ui, server)
