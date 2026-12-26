# Imitation of the GitHub Actions cache service (v2) and its blob store, for tests.
# Like the real one, it does not show a finished upload at once: the first lookup fails.
# Usage: start_mock_cache_service() returns the process and its URL.

mock_cache_app <- function() {
  parse_query <- \(text) {
    pairs <- strsplit(
      strsplit(sub("^[?]", "", text), "&")[[1]],
      "=",
      fixed = TRUE
    )
    stats::setNames(
      vapply(pairs, \(x) utils::URLdecode(x[2]), ""),
      vapply(pairs, \(x) x[1], "")
    ) |>
      as.list()
  }
  entries <- new.env()
  blobs <- new.env()
  json <- \(x, status = 200L) {
    list(
      status = status,
      headers = list("Content-Type" = "application/json"),
      body = as.character(jsonlite::toJSON(x, auto_unbox = TRUE))
    )
  }
  function(req) {
    body <- req$rook.input$read()
    if (startsWith(req$PATH_INFO, "/blob/")) {
      id <- basename(req$PATH_INFO)
      if (req$REQUEST_METHOD == "PUT") {
        query <- parse_query(req$QUERY_STRING)
        if (identical(query[["comp"]], "block")) {
          blobs[[paste0(id, "#", query[["blockid"]])]] <- body
        } else if (identical(query[["comp"]], "blocklist")) {
          if (!is.null(req$HTTP_X_MS_BLOB_TYPE)) {
            return(list(
              status = 400L,
              headers = list("x-ms-error-code" = "InvalidHeaderValue"),
              body = ""
            ))
          }
          list <- regmatches(
            rawToChar(body),
            gregexpr("(?<=<Latest>)[^<]+", rawToChar(body), perl = TRUE)
          )[[1]]
          blobs[[id]] <- do.call(
            c,
            lapply(paste0(id, "#", list), \(x) blobs[[x]])
          )
        } else if (is.null(req$HTTP_X_MS_BLOB_TYPE)) {
          return(json(list(), 400L))
        } else {
          blobs[[id]] <- body
        }
        return(json(list(), 201L))
      }
      if (is.null(blobs[[id]])) {
        return(json(list(), 404L))
      }
      return(list(status = 200L, headers = list(), body = blobs[[id]]))
    }
    if (!identical(req$HTTP_AUTHORIZATION, "Bearer mock-token")) {
      return(json(list(msg = "bad token"), 401L))
    }
    request <- jsonlite::fromJSON(rawToChar(body))
    id <- paste(request$key, request$version, sep = ".")
    url <- paste0("http://", req$HTTP_HOST, "/blob/", id)
    switch(
      basename(req$PATH_INFO),
      CreateCacheEntry = {
        if (!is.null(entries[[id]])) {
          return(json(list(code = "already_exists", msg = "exists"), 409L))
        }
        entries[[id]] <- "reserved"
        json(list(ok = TRUE, signed_upload_url = url))
      },
      FinalizeCacheEntryUpload = {
        ok <- as.numeric(request$size_bytes) == length(blobs[[id]])
        if (ok) {
          entries[[id]] <- "finished"
        }
        json(list(ok = ok, entry_id = "1"))
      },
      GetCacheEntryDownloadURL = {
        ids <- Filter(
          \(id) {
            any(startsWith(
              id,
              c(paste0(request$key, "."), request$restore_keys)
            ))
          },
          ls(entries)
        )
        states <- vapply(ids, \(id) entries[[id]], "")
        for (id in ids[states == "finished"]) {
          entries[[id]] <- "visible"
        }
        found <- ids[states == "visible"]
        json(list(
          ok = length(found) > 0,
          signed_download_url = if (length(found)) {
            paste0("http://", req$HTTP_HOST, "/blob/", found[1])
          } else {
            ""
          }
        ))
      }
    )
  }
}

start_mock_cache_service <- function() {
  port <- httpuv::randomPort()
  process <- callr::r_bg(
    \(app, port) httpuv::runServer("127.0.0.1", port, list(call = app())),
    args = list(app = mock_cache_app, port = port)
  )
  url <- paste0("http://127.0.0.1:", port, "/")
  for (i in 1:100) {
    up <- tryCatch(
      curl::curl_fetch_memory(paste0(url, "blob/none"))$status_code > 0,
      error = \(e) FALSE
    )
    if (up) {
      break
    }
    Sys.sleep(0.05)
  }
  list(process = process, url = url)
}
