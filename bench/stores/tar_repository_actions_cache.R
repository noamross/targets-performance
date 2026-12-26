#' Methods to store files in the GitHub Actions cache under their hash
#'
#' The service address and token come from `ACTIONS_RESULTS_URL` and
#' `ACTIONS_RUNTIME_TOKEN`, which GitHub gives to actions but not to `run` steps.
#' @param prefix Start of every cache key.
#' @returns A list of self-contained functions `upload`, `download`, `exists` and `list`.
actions_cache_methods <- function(prefix = "targets-cas-") {
  request <- quote(function(method, key, ...) {
    httr2::request(Sys.getenv("ACTIONS_RESULTS_URL")) |>
      httr2::req_url_path_append(
        "twirp/github.actions.results.api.v1.CacheService",
        method
      ) |>
      httr2::req_auth_bearer_token(Sys.getenv("ACTIONS_RUNTIME_TOKEN")) |>
      httr2::req_body_json(list(
        key = paste0(PREFIX, key),
        version = strrep("0", 64),
        ...
      )) |>
      httr2::req_error(is_error = \(response) {
        !httr2::resp_status(response) %in% c(200, 409)
      }) |>
      httr2::req_retry(max_tries = 5, retry_on_failure = TRUE)
  })
  request <- do.call(substitute, list(request, list(PREFIX = prefix)))
  # A finished upload can take a moment to show, so lookups can wait for it.
  # They also match keys with a suffix, see upload().
  lookup <- quote(function(key, seconds = 0) {
    last <- Sys.time() + seconds
    repeat {
      entry <- (REQUEST)(
        "GetCacheEntryDownloadURL",
        key,
        restore_keys = list(paste0(PREFIX, key))
      ) |>
        httr2::req_perform() |>
        httr2::resp_body_json()
      if (isTRUE(entry$ok) || Sys.time() >= last) {
        return(entry)
      }
      Sys.sleep(0.05)
    }
  })
  methods <- list(
    upload = function(key, path) {
      request <- REQUEST
      lookup <- LOOKUP
      ask <- \(...) httr2::resp_body_json(httr2::req_perform(request(...)))
      targets::tar_assert_not_dir(path)
      entry <- ask("CreateCacheEntry", key)
      if (!isTRUE(entry$ok)) {
        # Stored before, or a worker has started to store it and may have died.
        if (isTRUE(lookup(key, seconds = 5)$ok)) {
          return(invisible())
        }
        key <- paste0(key, "-", basename(tempfile("")))
        entry <- ask("CreateCacheEntry", key)
      }
      put <- \(body, ...) {
        httr2::request(entry$signed_upload_url) |>
          httr2::req_url_query(...) |>
          httr2::req_method("PUT") |>
          httr2::req_body_raw(body, "application/octet-stream") |>
          httr2::req_error(body = \(response) {
            httr2::resp_header(response, "x-ms-error-code")
          }) |>
          httr2::req_retry(max_tries = 5, retry_on_failure = TRUE)
      }
      # Several streams at once: a single one is slow over long distances.
      size <- file.size(path)
      block <- 8e6
      content <- file(path, "rb")
      on.exit(close(content))
      if (size <= block) {
        put(readBin(content, "raw", block)) |>
          httr2::req_headers("x-ms-blob-type" = "BlockBlob") |>
          httr2::req_perform()
      } else {
        ids <- vapply(
          sprintf("%06d", seq_len(ceiling(size / block))),
          \(id) jsonlite::base64_enc(charToRaw(id)),
          ""
        )
        lapply(ids, \(id) {
          put(readBin(content, "raw", block), comp = "block", blockid = id)
        }) |>
          httr2::req_perform_parallel(progress = FALSE, max_active = 8)
        list <- paste0("<Latest>", ids, "</Latest>", collapse = "")
        paste0("<BlockList>", list, "</BlockList>") |>
          put(comp = "blocklist") |>
          httr2::req_perform()
      }
      done <- ask(
        "FinalizeCacheEntryUpload",
        key,
        size_bytes = format(size, scientific = FALSE)
      )
      stopifnot(
        "the cache service did not accept the upload" = isTRUE(done$ok),
        "the upload does not show in the cache" = isTRUE(lookup(key, 60)$ok)
      )
    },
    download = function(key, path) {
      entry <- (LOOKUP)(key, seconds = 5)
      if (!isTRUE(entry$ok)) {
        stop("not in the GitHub Actions cache: ", key)
      }
      httr2::request(entry$signed_download_url) |>
        httr2::req_retry(max_tries = 5, retry_on_failure = TRUE) |>
        httr2::req_perform(path = path)
    },
    exists = function(key) {
      isTRUE((LOOKUP)(key)$ok)
    },
    list = function(keys) {
      request <- REQUEST
      found <- keys |>
        lapply(\(key) {
          request(
            "GetCacheEntryDownloadURL",
            key,
            restore_keys = list(paste0(PREFIX, key))
          )
        }) |>
        httr2::req_perform_parallel(progress = FALSE, max_active = 20) |>
        vapply(\(response) isTRUE(httr2::resp_body_json(response)$ok), NA)
      keys[found]
    }
  )
  values <- list(PREFIX = prefix, REQUEST = request)
  values$LOOKUP <- do.call(substitute, list(lookup, values))
  lapply(methods, \(method) {
    body(method) <- do.call(substitute, list(body(method), values))
    environment(method) <- globalenv()
    method
  })
}

#' Content-addressable storage for targets in the GitHub Actions cache
#'
#' @inheritParams actions_cache_methods
#' @returns A value for the `repository` argument of `tar_option_set()`.
tar_repository_actions_cache <- function(prefix = "targets-cas-") {
  do.call(
    targets::tar_repository_cas,
    c(actions_cache_methods(prefix), consistent = TRUE)
  )
}
