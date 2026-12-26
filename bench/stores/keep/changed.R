# After tar_make(): did it change the store? Prints changed=true or changed=false.
progress <- targets::tar_progress()$progress
message(
  "KEEP_TARGETS|",
  sum(progress == "completed"),
  "|",
  sum(progress == "skipped")
)
cat("changed=", tolower(any(progress != "skipped")), "\n", sep = "")
