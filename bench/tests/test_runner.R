# run_suite.R and the processes it starts: a benchmark over its memory cap is stopped together with its workers and
# nothing else; workers left behind are stopped; a crash counts as a failure; no second benchmark starts beside one.
# Run from bench/: Rscript tests/test_runner.R   (needs processx and ps; prints "ok" or stops)
rscript <- file.path(R.home("bin"), if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript")
unix <- .Platform$OS.type == "unix"
tmp <- normalizePath(tempfile("test-runner-"), mustWork = FALSE); dir.create(tmp)
f <- function(x) gsub("\\\\", "/", file.path(tmp, x))
wait_for <- function(path, s = 60) { t0 <- Sys.time(); while (!file.exists(path)) { if (difftime(Sys.time(), t0, units = "secs") > s) stop("timeout waiting for ", path); Sys.sleep(0.1) } }
handle <- function(pid) tryCatch(ps::ps_handle(as.integer(pid)), error = function(e) NULL)
# In a container nobody collects dead processes, so they stay in the list as zombies
alive <- function(pid) { h <- handle(pid); !is.null(h) && tryCatch(ps::ps_is_running(h) && ps::ps_status(h) != "zombie", error = function(e) FALSE) }
write_suite <- function(file, scripts, cap_gb) utils::write.csv(data.frame(script = f(scripts), topic = "t", args = "", cap_gb = cap_gb, min_cores = 1, min_ram_gb = 0, est_min = 1, ci = TRUE, needs = "", notes = ""), f(file), row.names = FALSE)
suite_args <- function(name) c("run_suite.R", paste0("suite=", f(paste0(name, ".csv"))), paste0("log=", f(paste0(name, "-log.csv"))))
say_pid <- function(file) sprintf("writeLines(as.character(Sys.getpid()), '%s'); invisible(file.rename('%s', '%s'))", f("tmp.pid"), f("tmp.pid"), f(file))
# As mirai does: through a shell that exits, so the worker is no longer in the benchmark's process tree
start_worker <- function(script) sprintf("system2('%s', '%s', wait = FALSE)", gsub("\\\\", "/", rscript), f(script))
# As crew does: on Windows this process stays when the script ends, while R takes the ones of system2() with it
leave_worker <- function(script) sprintf("invisible(processx::process$new('%s', '%s', cleanup = FALSE))", gsub("\\\\", "/", rscript), f(script))
ok <- c()

# 1. Memory cap: the benchmark does nothing itself, its detached worker uses 800 MB
writeLines(c(say_pid("hog.pid"), start_worker("worker.R"), "Sys.sleep(60)"), f("hog.R"))
writeLines(c(say_pid("worker.pid"), sprintf("while (!file.exists('%s')) Sys.sleep(0.1)", f("go")), "x <- runif(1e8); Sys.sleep(60)"), f("worker.R"))
write_suite("cap.csv", "hog.R", 0.5)
suite <- processx::process$new(rscript, suite_args("cap"), stdout = f("cap.txt"), stderr = "2>&1")
wait_for(f("worker.pid")); worker <- readLines(f("worker.pid")); Sys.sleep(0.5)
in_tree <- vapply(ps::ps_children(handle(readLines(f("hog.pid"))), recursive = TRUE), ps::ps_pid, 0L)
bystander <- processx::process$new(rscript, c("-e", "Sys.sleep(120)"))  # someone else's R, started later
Sys.sleep(1.5); invisible(file.create(f("go"))); suite$wait(60000); Sys.sleep(1)
log <- utils::read.csv(f("cap-log.csv"))
ok <- c(ok, worker_was_detached = !unix || !as.integer(worker) %in% in_tree, killed_for_memory = log$status == 137L && log$killed == "memory", bystander_alive = bystander$is_alive(), worker_stopped = !alive(worker))
invisible(bystander$kill()); if (alive(worker)) ps::ps_kill(handle(worker)); invisible(suite$kill())

# 2. A script that ends but leaves a worker behind, and one that notes whether that worker is gone and is then killed by a signal
dump(c("handle", "alive"), f("alive.R"))
writeLines(c(sprintf("source('%s'); writeLines(as.character(!alive(readLines('%s'))), '%s')", f("alive.R"), f("idle.pid"), f("gone.txt")), if (unix) "tools::pskill(Sys.getpid(), tools::SIGKILL); Sys.sleep(5)" else "quit(status = 3)"), f("crash.R"))
writeLines(c(leave_worker("idle.R"), sprintf("while (!file.exists('%s')) Sys.sleep(0.1)", f("idle.pid"))), f("leaver.R"))
writeLines(c(say_pid("idle.pid"), "Sys.sleep(60)"), f("idle.R"))
write_suite("crash.csv", c("leaver.R", "crash.R"), 1)
run <- processx::run(rscript, suite_args("crash"), error_on_status = FALSE, stderr_to_stdout = TRUE); crash_out <- run$stdout
log <- utils::read.csv(f("crash-log.csv")); idle <- readLines(f("idle.pid"))
ok <- c(ok, crash_is_a_failure = run$status == 1L && grepl("1 ok, 1 failed, 0 skipped", run$stdout, fixed = TRUE), signal_in_log = log$status[2] == (if (unix) 137L else 3L), left_worker_stopped = readLines(f("gone.txt")) == "TRUE" && grepl("stopped [0-9]+ process", run$stdout))
if (alive(idle)) ps::ps_kill(handle(idle))

# 3. A benchmark that is running already, started as run_suite.R starts them
script <- utils::read.csv("suite.csv")$script[1]
dir.create(dirname(f(script))); writeLines("Sys.sleep(60)", f(script)); writeLines("cat('ran')", f("quick.R")); write_suite("second.csv", "quick.R", 1)
other <- processx::process$new(rscript, script, wd = tmp); Sys.sleep(1.5)
run <- processx::run(rscript, suite_args("second"), error_on_status = FALSE, stderr_to_stdout = TRUE, env = c("current", BENCH_ALLOW_CONCURRENT = ""))
invisible(other$kill_tree())
ok <- c(ok, second_refused = run$status != 0 && grepl("another benchmark is running", run$stdout, fixed = TRUE))

if (!all(ok)) { print(ok); cat(readLines(f("cap.txt")), crash_out, run$stdout, sep = "\n"); stop("runner test failed: ", toString(names(ok)[!ok]), call. = FALSE) }
unlink(c(tmp, Sys.glob("ci/logs/*test-runner-*")), recursive = TRUE)
cat("ok\n")
