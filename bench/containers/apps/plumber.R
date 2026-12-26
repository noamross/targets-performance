# plumber API: one blocking and one async route.
mirai::daemons(as.integer(Sys.getenv("WORKERS", "4")))

#* @get /ping
#* @serializer unboxedJSON
function() list(ok = TRUE)

#* @get /sync
#* @serializer unboxedJSON
function(secs = 1) {
  Sys.sleep(as.numeric(secs))
  list(pid = Sys.getpid())
}

#* @get /async
#* @serializer unboxedJSON
function(secs = 1) {
  mirai::mirai({
    Sys.sleep(secs)
    list(pid = Sys.getpid())
  }, secs = as.numeric(secs))
}
