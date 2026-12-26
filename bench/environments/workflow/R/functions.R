fetch_file <- function(url, path) {
  httr2::request(url) |>
    httr2::req_retry(max_tries = 3) |>
    httr2::req_perform(path = path)
  path
}

csv_to_parquet <- function(csv, path) {
  penguins <- readr::read_csv(csv, na = "NA", show_col_types = FALSE)
  stopifnot(nrow(penguins) == 344)
  arrow::write_parquet(penguins, path, compression = "zstd")
  path
}

summarise_species <- function(parquet) {
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  DBI::dbGetQuery(con, sprintf(
    "select species, count(*)::integer n, avg(body_mass_g) mass from '%s' group by species order by species",
    parquet
  ))
}

fit_species <- function(parquet, species) {
  penguins <- nanoparquet::read_parquet(parquet)
  penguins <- penguins[penguins$species == species, ]
  fit <- lm(body_mass_g ~ flipper_length_mm, data = penguins)
  Sys.sleep(0.5)
  tibble::tibble(species, slope = coef(fit)[[2]], pid = Sys.getpid())
}

# Shared read-only data: one copy in shared memory, read by every daemon.
bootstrap_mirai <- function(parquet, reps) {
  mass <- mori::share(na.omit(nanoparquet::read_parquet(parquet)$body_mass_g))
  mirai::daemons(2, seed = 1L, .compute = "boot")
  on.exit(mirai::daemons(0, .compute = "boot"))
  jobs <- mirai::mirai_map(
    seq_len(reps), \(i, mass) mean(sample(mass, replace = TRUE)),
    .args = list(mass = mass), .compute = "boot"
  )
  means <- unlist(jobs[])
  stopifnot(length(means) == reps, is.numeric(means))
  quantile(means, c(0.025, 0.975))
}

bootstrap_mizu <- function(parquet, reps) {
  mass <- as.numeric(na.omit(nanoparquet::read_parquet(parquet)$body_mass_g))
  pool <- mizu::mizu_pool(2L)
  on.exit(mizu::mizu_pool_stop(pool))
  jobs <- mizu::mizu_map(
    pool, seq_len(reps), \(i, mass) mean(sample(mass, replace = TRUE)),
    mass = mass, .seed = 1L
  )
  means <- unlist(mizu::mizu_collect(jobs))
  stopifnot(length(means) == reps, is.numeric(means))
  quantile(means, c(0.025, 0.975))
}

# q2 2.0.55 writes scratch files beside its input, so parallel branches need
# their own copy, and it ignores -P, so parameters go in as metadata.
render_q2 <- function(input, output, ...) {
  copy <- sub("[.]html$", ".qmd", output)
  if (copy != input) {
    file.copy(input, copy, overwrite = TRUE)
    on.exit(file.remove(copy))
  }
  params <- list(...)
  args <- c("render", copy)
  if (length(params)) {
    pairs <- paste0(names(params), ": ", params, collapse = ", ")
    args <- c(args, "-M", shQuote(sprintf("params:{%s}", pairs)))
  }
  log <- suppressWarnings(system2("q2", args, stdout = TRUE, stderr = TRUE))
  if (!is.null(attr(log, "status"))) stop(paste(tail(log, 5), collapse = "\n"))
  output
}
