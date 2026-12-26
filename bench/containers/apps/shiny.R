# Shiny app: one fast output and one slow task that runs in a mirai worker.
library(shiny)
mirai::daemons(as.integer(Sys.getenv("WORKERS", "4")))

ui <- fluidPage(
  numericInput("n", "Fast input", 1),
  textOutput("fast"),
  numericInput("secs", "Seconds", 1),
  actionButton("go", "Run slow task"),
  textOutput("slow")
)

server <- function(input, output, session) {
  task <- ExtendedTask$new(function(secs) {
    mirai::mirai({
      Sys.sleep(secs)
      Sys.getpid()
    }, secs = secs)
  })
  observeEvent(input$go, task$invoke(input$secs), ignoreInit = TRUE)
  output$fast <- renderText(paste("n is", input$n))
  output$slow <- renderText(paste("done in process", task$result()))
}

shinyApp(ui, server)
