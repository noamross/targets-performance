# Runs once during the build, which records what R needs to load.
for (f in list.files("R", full.names = TRUE)) source(f)
writeLines('{"species": "Gentoo", "label": ""}', "/tmp/request.json")
cat(answer("/tmp/request.json"), "\n")
