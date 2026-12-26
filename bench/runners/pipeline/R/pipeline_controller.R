#' Workers for the pipeline: none, on this computer, or also on other GitHub runners
#'
#' @param workers Largest number of workers at once.
#' @param submit Program that starts workers from a Slurm job script, or "".
#' @param seconds_idle Time after which a worker without tasks stops.
pipeline_controller <- function(workers, submit, seconds_idle) {
  if (workers < 1) {
    return(NULL)
  }
  logs <- Sys.getenv("WORKER_LOGS")
  if (!nzchar(submit)) {
    return(crew::crew_controller_local(
      workers = workers,
      seconds_idle = seconds_idle,
      options_local = crew::crew_options_local(
        log_directory = if (nzchar(logs)) logs
      )
    ))
  }
  crew.cluster::crew_controller_slurm(
    name = "github",
    workers = workers,
    host = "127.0.0.1",
    port = 5555,
    seconds_idle = seconds_idle,
    seconds_launch = 180,
    tls = crew::crew_tls(mode = Sys.getenv("CREW_TLS", "automatic")),
    options_cluster = crew.cluster::crew_options_slurm(
      command_submit = submit,
      verbose = TRUE
    )
  )
}
