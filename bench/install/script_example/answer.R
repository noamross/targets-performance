# /// script
# [dependencies]
# R = ">= 4.6"
# jsonlite = ">= 2.0"
#
# [tool.rig]
# exclude-newer = "2026-12-24"
# platforms = ["x86_64-unknown-linux-gnu", "aarch64-unknown-linux-gnu", "aarch64-apple-darwin"]
# ///

# A small answer as JSON. Runs with `rig run answer.R`, and in WebAssembly.
source("R/slope.R")
cat(jsonlite::toJSON(lapply(c("Adelie", "Gentoo"), slope), auto_unbox = TRUE), "\n")
