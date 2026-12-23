# write_result(): a rerun replaces its old rows and keeps the others, also when it brings a new column.
# Run from bench/: Rscript tests/test_common.R   (prints "ok" or stops)
source("_common.R")
f <- tempfile(fileext = ".csv")
write_result(data.frame(topic = "t", task = c("a", "b"), n = 1, method = "m", wall_s = c(1, 2)), f)
write_result(data.frame(topic = "t", task = "a", n = 1, method = "m", wall_s = 9, pss_peak_mb = 5), f)
d <- read.csv(f)
stopifnot(nrow(d) == 2, d$wall_s[d$task == "a"] == 9, d$pss_peak_mb[d$task == "a"] == 5, d$wall_s[d$task == "b"] == 2, is.na(d$pss_peak_mb[d$task == "b"]))
write_result(data.frame(topic = "t", task = c("a", "b"), n = 1, method = "m", wall_s = 3, pss_peak_mb = 6, extra = 7), f) # every old row replaced
stopifnot(nrow(read.csv(f)) == 2, all(read.csv(f)$extra == 7))
unlink(f)
cat("ok\n")
