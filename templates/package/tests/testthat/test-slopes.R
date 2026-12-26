test_that("slopes() gives the slope of each group", {
  data <- data.frame(
    y = c(1, 3, 5, 9, 6, 3),
    x = c(1, 2, 3, 1, 2, 3),
    g = rep(c("up", "down"), each = 3)
  )
  expect_equal(
    slopes(data, y = "y", x = "x", by = "g"),
    data.frame(group = c("down", "up"), n = c(3, 3), slope = c(-3, 2))
  )
})

test_that("slopes() names a column that is not there", {
  expect_error(slopes(iris, y = "a", x = "Sepal.Length", by = "Species"), '"a"')
})
