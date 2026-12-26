# Is the library made of real files? Prints FACT|name|value lines.
lib <- .libPaths()[[1]]
count <- function(...) length(system2("find", c(...), stdout = TRUE))
cat(sprintf(
  "FACT|%s|%s\n",
  c("library_packages", "library_files", "symlinked_packages", "hard_linked_files"),
  c(
    length(list.dirs(lib, recursive = FALSE)),
    count("-L", lib, "-type", "f"),
    count(lib, "-maxdepth", "1", "-type", "l"),
    count("-L", lib, "-type", "f", "-links", "+1")
  )
), sep = "")
