# Which package sources have a prebuilt binary of the packages people use?
#
#   Rscript bench/install/coverage.R <index_dir>
#
# 1. For each package of the matrix (bench/packages/packages.csv), which sources have a binary?
# 2. For a random sample of CRAN, what share does each source have?
#
# Inputs: package indexes fetched by bench/install/fetch_indexes.sh into <index_dir> (vintage: their
# file dates) and live HEAD requests to p3m.dev.
# Writes: bench/install/results/availability.csv (one row per package and source), bench/install/results/coverage.csv (shares)

library(dplyr)
library(purrr)
library(httr2)

args <- commandArgs(trailingOnly = TRUE)
index_dir <- args[[1]]
stopifnot(dir.exists(index_dir))

r_minor <- "4.6"
sample_size <- 400
sample_seed <- 20261225
out_dir <- "bench/install/results"

# Package sets ----

cran <- read.dcf(
  gzfile(file.path(index_dir, "cran_src.gz")),
  fields = c("Package", "Version", "NeedsCompilation")
)
cran <- as_tibble(cran) |> distinct(Package, .keep_all = TRUE)
chosen <- intersect(read.csv("bench/packages/packages.csv")$package, cran$Package)
set.seed(sample_seed)
cran_sample <- sort(sample(cran$Package, sample_size))

# Static indexes ----

wasm <- read.dcf(gzfile(file.path(index_dir, "wasm.gz")), fields = "Package")
deb_names <- function(file) {
  lines <- grep("^Package: r-cran-", readLines(gzfile(file)), value = TRUE)
  sub("^Package: r-cran-", "", lines)
}
r2u <- c(
  deb_names(file.path(index_dir, "r2u_noble_amd64.gz")),
  deb_names(file.path(index_dir, "r2u_noble_all.gz"))
)
ubuntu <- deb_names(file.path(index_dir, "noble_universe.gz"))
conda <- readLines(file.path(index_dir, "conda_r_names.txt"))
conda_r46 <- readLines(file.path(index_dir, "conda_r46_names.txt"))
freebsd <- read.csv(file.path(index_dir, "freebsd_r_names.csv"))$package

in_index <- list(
  webr_wasm = \(p) p %in% wasm[, "Package"],
  conda_forge = \(p) paste0("r-", tolower(p)) %in% conda,
  conda_forge_r46 = \(p) paste0("r-", tolower(p)) %in% conda_r46,
  r2u_noble = \(p) tolower(p) %in% r2u,
  ubuntu_noble_apt = \(p) tolower(p) %in% ubuntu,
  freebsd_pkg = \(p) tolower(p) %in% tolower(sub("^R-cran-", "", freebsd))
)

# P3M answers per file whether it is a binary ----

p3m_head <- function(pkgs, platform) {
  versions <- cran$Version[match(pkgs, cran$Package)]
  urls <- sprintf(
    "https://p3m.dev/cran/latest/bin/linux/%s/%s/src/contrib/%s_%s.tar.gz",
    platform,
    r_minor,
    pkgs,
    versions
  )
  reqs <- map(urls, \(u) {
    request(u) |>
      req_method("HEAD") |>
      req_user_agent(sprintf(
        "R/%s.1 R (%s.1 x86_64-pc-linux-gnu x86_64 linux-gnu)",
        r_minor,
        r_minor
      )) |>
      req_retry(max_tries = 4) |>
      req_error(is_error = \(resp) FALSE)
  })
  resps <- req_perform_parallel(
    reqs,
    max_active = 8,
    on_error = "continue",
    progress = FALSE
  )
  tibble(
    package = pkgs,
    source = paste0("p3m_", platform),
    binary = map_lgl(resps, \(r) {
      inherits(r, "httr2_response") &&
        resp_status(r) == 200 &&
        identical(resp_header(r, "x-package-type"), "binary")
    }),
    bytes = map_dbl(resps, \(r) {
      if (!inherits(r, "httr2_response")) {
        return(NA_real_)
      }
      as.numeric(resp_header(r, "content-length") %||% NA)
    })
  )
}

platforms <- c(
  "manylinux_2_28-x86_64",
  "manylinux_2_28-aarch64",
  "noble-x86_64"
)

score <- function(pkgs, set_name) {
  static <- imap(in_index, \(f, nm) {
    tibble(package = pkgs, source = nm, binary = f(pkgs), bytes = NA_real_)
  })
  live <- map(platforms, \(pl) p3m_head(pkgs, pl))
  list_rbind(c(unname(static), live)) |> mutate(set = set_name, .before = 1)
}

detail <- bind_rows(score(chosen, "matrix"), score(cran_sample, "cran_sample"))
n_sources <- length(in_index) + length(platforms)
stopifnot(
  !anyNA(detail$binary),
  !anyNA(detail$source),
  nrow(detail) == n_sources * (length(chosen) + length(cran_sample))
)
detail <- detail |>
  left_join(
    select(cran, package = Package, compiled = NeedsCompilation),
    join_by(package)
  )

summary_tbl <- detail |>
  summarise(
    n = n(),
    n_binary = sum(binary),
    pct_binary = round(100 * mean(binary), 1),
    n_compiled = sum(compiled == "yes", na.rm = TRUE),
    n_compiled_binary = sum(binary & compiled == "yes", na.rm = TRUE),
    mb_binary = round(sum(bytes[binary]) / 1e6, 1),
    .by = c(set, source)
  ) |>
  mutate(as_of = as.character(Sys.Date()))

write.csv(summary_tbl, file.path(out_dir, "coverage.csv"), row.names = FALSE)
detail |>
  mutate(mb = round(bytes / 1e6, 2), bytes = NULL) |>
  write.csv(file.path(out_dir, "availability.csv"), row.names = FALSE, na = "")
print(as.data.frame(summary_tbl))
