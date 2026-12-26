# Restore the targets store from R2, build what is out of date, and save the store again.
url <- "http://bucket.local/targets-store.tar.gz"
archive <- tempfile(fileext = ".tar.gz")
if (curl::curl_fetch_disk(url, archive)$status_code == 200) untar(archive)
targets::tar_make(reporter = "silent")
progress <- table(targets::tar_progress()$progress)
tar(archive, c("_targets", "fits.parquet"), compression = "gzip", tar = "internal")
stopifnot(curl::curl_upload(archive, url, verbose = FALSE)$status_code == 201)
cat(paste(names(progress), progress, collapse = ", "), "\n")
