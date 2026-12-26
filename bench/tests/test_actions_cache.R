# The store in the Actions cache, against an imitation of GitHub's service.
# Run from bench/: Rscript tests/test_actions_cache.R   (prints "ok" or stops)
library(testthat)
source("tests/mock_cache_service.R")
source("stores/tar_repository_actions_cache.R")

service <- start_mock_cache_service()
Sys.setenv(ACTIONS_RESULTS_URL = service$url, ACTIONS_RUNTIME_TOKEN = "mock-token")

test_that("a file survives a round trip", {
  repository <- actions_cache_methods()
  file <- withr::local_tempfile()
  copy <- withr::local_tempfile()
  bytes <- as.raw(sample(0:255, 1e5, TRUE))
  writeBin(bytes, file)
  expect_false(repository$exists("aaa"))
  repository$upload("aaa", file)
  expect_true(repository$exists("aaa"))
  repository$download("aaa", copy)
  expect_identical(readBin(copy, "raw", 2e5), bytes)
})

test_that("a large file survives a round trip in blocks", {
  repository <- actions_cache_methods()
  file <- withr::local_tempfile()
  copy <- withr::local_tempfile()
  writeBin(openssl::rand_bytes(2e7 + 1), file)
  repository$upload("big", file)
  repository$download("big", copy)
  expect_identical(tools::md5sum(copy)[[1]], tools::md5sum(file)[[1]])
})

test_that("many keys are looked up at once", {
  repository <- actions_cache_methods()
  file <- withr::local_tempfile(lines = "x")
  for (key in c("l1", "l2", "l3")) {
    repository$upload(key, file)
  }
  expect_identical(repository$list(c("l3", "no", "l1")), c("l3", "l1"))
  expect_identical(repository$list(character()), character())
})

test_that("storing the same content again is not an error", {
  repository <- actions_cache_methods()
  file <- withr::local_tempfile(lines = "same")
  repository$upload("bbb", file)
  expect_no_error(repository$upload("bbb", file))
})

test_that("an upload that was cut off does not block the same content", {
  httr2::request(service$url) |>
    httr2::req_url_path_append("CreateCacheEntry") |>
    httr2::req_auth_bearer_token("mock-token") |>
    httr2::req_body_json(list(
      key = "targets-cas-ccc",
      version = strrep("0", 64)
    )) |>
    httr2::req_perform()
  repository <- actions_cache_methods()
  file <- withr::local_tempfile(lines = "second try")
  copy <- withr::local_tempfile()
  expect_false(repository$exists("ccc"))
  repository$upload("ccc", file)
  expect_true(repository$exists("ccc"))
  repository$download("ccc", copy)
  expect_identical(readLines(copy), "second try")
})

test_that("a missing key is an error on download", {
  repository <- actions_cache_methods()
  expect_error(repository$download("zzz", withr::local_tempfile()), "zzz")
})

test_that("a directory is refused", {
  expect_error(
    actions_cache_methods()$upload("ddd", withr::local_tempdir()),
    "dir"
  )
})

test_that("a pipeline on workers without a shared disk uses only the cache", {
  code <- normalizePath("stores/tar_repository_actions_cache.R")
  withr::local_dir(withr::local_tempdir())
  file.copy(code, "repository.R")
  targets::tar_script({
    source("repository.R")
    targets::tar_option_set(
      repository = tar_repository_actions_cache(),
      storage = "worker",
      retrieval = "worker",
      controller = crew::crew_controller_local(workers = 2, seconds_idle = 5)
    )
    list(
      targets::tar_target(x, 1:4),
      targets::tar_target(y, x * 10, pattern = map(x)),
      targets::tar_target(z, sum(y)),
      targets::tar_target(
        f,
        {
          writeLines(as.character(z), "out.txt")
          "out.txt"
        },
        format = "file"
      )
    )
  })
  targets::tar_make(reporter = "silent")
  withr::local_envvar(TAR_ASK = "false")
  expect_identical(targets::tar_read(z), 100)
  expect_length(list.files("_targets/objects"), 0)
  unlink("out.txt")
  targets::tar_make(reporter = "silent")
  expect_true(all(targets::tar_progress()$progress == "skipped"))
})

service$process$kill()
cat("ok\n")
