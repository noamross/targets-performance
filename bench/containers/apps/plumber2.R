# plumber2 API: one blocking and one async route.
mirai::daemons(as.integer(Sys.getenv("WORKERS", "4")))

#* @get /ping
#* @serializer unboxedJSON
function() list(ok = TRUE)

#* @get /sync
#* @query secs:number(1)
#* @serializer unboxedJSON
function(query) {
  Sys.sleep(query$secs)
  list(pid = Sys.getpid())
}

#* @get /async
#* @query secs:number(1)
#* @serializer unboxedJSON
#* @async
function(query) {
  Sys.sleep(query$secs)
  list(pid = Sys.getpid())
}
