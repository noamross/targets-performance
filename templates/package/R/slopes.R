#' How fast one measure rises with another
#'
#' @param data A data frame.
#' @param y,x,by Names of columns: the outcome, the predictor and the group.
#' @returns A data frame with one row per group: its name, the number of
#'   complete rows and the slope of a linear model.
#' @export
#' @examples
#' slopes(iris, y = "Petal.Length", x = "Sepal.Length", by = "Species")
slopes <- function(data, y, x, by) {
  absent <- setdiff(c(y, x, by), names(data))
  if (length(absent) > 0) {
    cli::cli_abort("{.arg data} has no column {.val {absent}}.")
  }
  groups <- split(data, data[[by]], drop = TRUE)
  fits <- lapply(groups, \(one) stats::lm(stats::reformulate(x, y), one))
  data.frame(
    group = names(fits),
    n = vapply(fits, stats::nobs, numeric(1), USE.NAMES = FALSE),
    slope = vapply(
      fits,
      \(fit) stats::coef(fit)[[2]],
      numeric(1),
      USE.NAMES = FALSE
    )
  )
}
