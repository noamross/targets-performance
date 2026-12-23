# Parallelism: workers, branches and threads


**When this matters.** The build is slow and the machine has idle cores, or a parallel build is slower or uses more memory than expected. Parallel R work happens at three levels: **pipeline workers** (crew runs independent targets at once), **branches** (dynamic or static branches give workers more independent pieces), and **threads or a process pool inside a target** (threads in data.table, collapse, BLAS, duckdb, arrow, qs2, Stan; a pool of R processes for an R-level loop). Speed comes from using the right level, and from never stacking them so that workers × threads exceeds the cores.

## Before changing anything

Ask the user where the pipeline runs (laptop, CI runner, shared server, container), how many cores and how much free memory it may use, and whether others share the machine. Then run:

- `machine_profile.R`: cores, *available* memory, container CPU/memory limits, thread defaults per package, BLAS.
- `tar_dag.R workers=1,2,4,8`: maximum useful speedup (total seconds / critical path; with dynamic branches the second ratio that it prints) and predicted wall time per worker count. If the speedup bound is 1.5x, eight workers cannot help; shorten the critical path instead.

## Pipeline workers (crew)

With 24 independent 2-second targets, wall time fell from 50 s (serial) to 27 s, 15 s and 11 s with 2, 4 and 6 workers. Each worker is a separate R process: peak memory grew from 337 MB to 1.6 GB. Source: benchmark results `targets_mech/c1_nproc.csv` (Darwin arm64, 12 cores, R 4.6.2; run 2026-11-03; `retrieval = "worker"`).

Workers have fixed costs: start-up (seconds) and a round trip per target. 200 targets of 20 ms took 5.2 s serially; one crew worker took 7.1 s, and six workers still needed 3.2 s because the main process dispatches targets one at a time. Tiny targets do not parallelize; batch them (`branching.md`) or run them in the main process with `deployment = "main"`.

A portable pattern: size the controller from an environment variable, serial by default, so laptops, CI and servers each choose their worker count.

``` r
# _targets.R
nproc <- as.integer(Sys.getenv("NPROC", "1"))
Sys.setenv(OMP_NUM_THREADS = "1", OPENBLAS_NUM_THREADS = "1", R_DATATABLE_NUM_THREADS = "1")  # before workers start
tar_option_set(
  controller = if (nproc > 1) crew::crew_controller_local(workers = nproc, seconds_idle = 60),
  deployment = if (nproc > 1) "worker" else "main"
)
```

Rate-limited hosts get their own one-worker controller in a `crew_controller_group()`, and their fetch targets set `resources = tar_resources(crew = tar_resources_crew(controller = "<host>"))` (see `remote-data.md`).

## Threads inside a target

One multithreaded target can match many single-threaded branches with far less memory. Six data.table jobs:

| setup                                    | wall  | peak memory |
|:-----------------------------------------|:------|:------------|
| 1 target, 6 jobs in sequence, 6 threads  | 4.7 s | 792 MB      |
| 1 target, 1 thread                       | 9.1 s | 783 MB      |
| 6 branches x 1 thread (NPROC = 6)        | 5.0 s | 3.3 GB      |
| 6 branches x 2 threads (12 threads)      | 4.9 s | 3.3 GB      |
| 6 branches x 6 threads (36 on 12 cores)  | 6.2 s | 3.4 GB      |
| 6 branches x 12 threads (72 on 12 cores) | 11 s  | 3.4 GB      |

Source: benchmark results `targets_mech/c8_level.csv` (Darwin arm64, 12 cores, R 4.6.2; run 2026-11-03; `retrieval = "worker"`). First of two repetitions shown.

So a one-off heavy step (a big sort, join or grouped summary in a single bottleneck target) is often better served by threads in that one target than by splitting it into branches: no worker start-up, no extra copies, and the same wall time when the work is memory-bandwidth-bound. Split into branches when the pieces are independent and CPU-bound, when each piece is long enough to amortize overhead, or for the organization and caching benefits in `branching.md`.

Model fitting follows the same rule. A package that runs MCMC chains in parallel inside one call (cmdstanr `parallel_chains`, brms `cores`) uses threads well for one or a few fits; split chains or fits into branches only when many cores are idle, compilation is cached, and seeds are set per branch. Keep chains × threads per chain × workers ≤ cores.

## A parallel map inside one target

Sometimes the bottleneck target is an R-level loop over many independent elements that cannot be vectorized (`vectorization.md`) and calls no threaded package. crew does not help: it runs whole targets. Splitting the loop into branches works but pays per-target overhead (`branching.md`). The third option is a pool of worker processes started inside the target's function.

The benchmark ran the same loop with 4 workers under mizu (a shared-memory task pool; experimental[^1], one machine only[^2]), mirai, a `parallel` PSOCK cluster and, on Unix, forking. Seconds per call, pools already running; every parallel result was checked `identical()` to the serial one:

| method | tiny | medium | uneven | big input |
|:---|:---|:---|:---|:---|
| serial `lapply` | 182 ms | 1.5 s | 1.4 s | 187 ms |
| `mizu_map` | 53 ms | 385 ms | 382 ms | 56 ms |
| `mirai_map`, one task per element | 8.4 s | 408 ms | 400 ms | 344 ms |
| `mirai_map`, one chunk per worker | 66 ms |  | 977 ms |  |
| `mirai_map`, input exported to each worker first |  |  |  | 139 ms |
| `mirai_map`, input in `mori::share()` |  |  |  | 55 ms |
| `parLapply` (PSOCK cluster, one chunk per worker) | 65 ms | 379 ms | 974 ms | 132 ms |
| `parLapplyLB` (PSOCK cluster, load-balanced) |  |  | 656 ms |  |
| `mclapply` (fork; Unix only) | 79 ms | 432 ms | 428 ms | 63 ms |

Source: benchmark results `targets_mech/c10_mizu.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-20). Tiny: 1e5 elements of about 1.8 µs each. Medium: 240 elements of about 6.1 ms each. Uneven: 240 elements whose cost grows with the cube of the index. Big input: 16 tasks; data frame of 19 MB sent with each call (not cached on workers between repetitions).

What the rows say:

- **Elements of a few milliseconds: the framework does not matter.** Every pool gave about the same time (3.8x faster than serial with mizu, 3.6x with `mirai_map`). Use what the project already has.
- **Tiny elements: never send one task per element over sockets.** `mirai_map` with one task per element was 46x *slower than the serial loop*. The same work in one chunk per worker was 2.8x faster than serial, as was chunked `parLapply`. `mizu_map` does the chunking itself (3.4x faster than serial): workers claim ranges of elements from shared memory and take over each other's queued work[^3]. mizu's own benchmark reports 40x against mirai on 2,000 tasks of 10 µs[^4].
- **Uneven elements: contiguous fixed chunks leave workers idle.** The benchmark is the worst case for them: cost rises with the index, so the last chunk holds most of the work. One contiguous chunk per worker took 2.6x as long as `mizu_map`, which rebalances while running. One task per element (`mirai_map`) balanced equally well because the elements were large enough, and so did `mclapply`, which deals elements out in turn (428 ms). Without mizu, shuffle or interleave the elements before chunking, or use more chunks than workers.
- **A big read-only input: share it, do not copy it.** Passing the data frame through `mirai_map(.args = )` copies it once per task (6.1x as long as mizu); exporting it to each worker first copies it once per worker (2.5x). mizu passes vectors and data frames as views of shared memory[^5]; `mori::share()` with mirai did the same (55 ms vs 56 ms; see `shared-inputs.md`).
- **Starting a pool costs a fraction of a second**: 196 ms for mizu, 391 ms for mirai daemons and 208 ms for a PSOCK cluster, including a first task and shutdown. A target pays it on every build, so the loop must take well over that to gain.

Inside a pipeline, a target that mapped 5e5 tiny elements took 990 ms with `lapply`, 460 ms with a mizu pool started and stopped inside the target, and 710 ms with chunked mirai daemons under their own compute profile. The same targets on a crew worker took 1.1 s, 487 ms and 705 ms: an inner pool works inside a crew worker[^6], but each crew worker then starts its own pool, so count crew workers × pool size against the cores.

With mirai, which crew already installs:

``` r
# R/simulate_all.R
simulate_all <- function(ids, lookup, n_workers = as.integer(Sys.getenv("NPROC_INNER", "1"))) {
  chunks <- split(ids, ceiling(seq_along(ids) / 50))  # 50 elements each, whatever the number of workers
  run_chunk <- function(chunk, f, lookup) vapply(chunk, f, 0, lookup = lookup, USE.NAMES = FALSE)
  environment(run_chunk) <- globalenv()  # do not send this function's own variables with every task
  mirai::daemons(max(1L, n_workers), seed = targets::tar_seed_get(), .compute = "inner")
  on.exit(mirai::daemons(0, .compute = "inner"))
  res <- mirai::mirai_map(chunks, run_chunk, .args = list(f = simulate_one, lookup = lookup), .compute = "inner")
  unlist(res[mirai::.stop], use.names = FALSE)  # .stop: an error in one chunk fails the target
}
```

- **Random numbers: hand the seed on and fix the number of chunks.** {targets} gives each target its own seed, but processes that you start inside a target do not know it. mirai starts one stream of random numbers per task[^7], so the result depends on how the work is cut up. Four runs with 2 and 4 workers gave 4 different results without a seed, 2 with a seed and one chunk per worker, and 1 with a seed and always 4 chunks. Source: benchmark results `repeatable/runs.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-22).
- `.compute = "inner"` keeps the pool apart from the crew workers. The function above gave identical results with 1, 2 and 4 inner workers, also on a crew worker.
- Pass every function and object that a chunk needs through `.args`. Large inputs travel with each chunk: wrap them in `mori::share()` first (`shared-inputs.md`).

With mizu:

``` r
# R/score_all.R: a mizu pool that lives for one target build
score_all <- function(ids, lookup, n_workers = as.integer(Sys.getenv("NPROC_INNER", "1"))) {
  if (n_workers < 2L) return(vapply(ids, score_one, 0, lookup = lookup, USE.NAMES = FALSE))
  pool <- mizu::mizu_pool(n_workers = n_workers)
  on.exit(mizu::mizu_pool_stop(pool))
  mizu::mizu_collect(mizu::mizu_map(pool, ids, score_one, lookup = lookup, .template = numeric(1)))
}
```

Rules that differ from crew and mirai:

- Random numbers: `mizu_map(.seed = targets::tar_seed_get())` gives every element its own stream, so the number of chunks and workers does not change the result.
- A task sees only what is passed by name (`lookup = lookup` above); there is no detection of globals[^8]. Workers attach only base packages and mizu: write `pkg::fn()` inside the mapped function. A helper the mapped function calls must be an argument or be defined inside it.
- Always stop the pool (`on.exit()`); otherwise its workers outlive the target[^9].
- `.template` (like `vapply()`'s `FUN.VALUE`) writes results straight into shared memory[^10].
- Linux containers need a larger `/dev/shm` (`docker run --shm-size=4g`) and kernel 5.3 or later[^11].
- mizu is a new dependency with an unstable API: ask before installing it, pin its version, and keep the serial fallback shown above. Where a new dependency is not wanted, chunked `mirai_map` (several chunks per worker when element costs are uneven, a fixed number of chunks with random numbers) plus `mori::share()` for big inputs gets most of the gain.

## Oversubscription

When workers × threads per worker exceeds the cores, threads compete for the CPU and targets can slow down:

- 6 mirai workers each running data.table: 1.5 s with 1 thread each, 2.1 s with data.table's default (half the CPUs each), 9.5 s with all CPUs each. Source: benchmark results `startup/oversubscribe.csv` (run 2026-11-03). On 7 CI platforms, all CPUs each took 0.80x to 3.6x as long as 1 thread each: much longer on Linux x64, no longer on Linux arm64, macOS x64 and Windows.
- 3 workers doing BLAS work in a 6-CPU Linux container (OpenBLAS pthreads): 2.0 s with 2 threads each, 2.9 s with 1, 8.1 s with 6, and 40 s with the default (all host CPUs, ignoring the container limit). Source: benchmark results `blas/blas_workers_linux.csv` (Linux aarch64, 12 cores, R 4.6.2; run 2026-11-03; not run on the CI platforms).

Defaults that oversubscribe under parallel workers: data.table (half the logical CPUs), OpenBLAS and OpenMP (all CPUs), arrow (all CPUs), duckdb (all CPUs, and 80% of RAM as `memory_limit` per process). collapse, kit, qs2 and Rfast default to 1 thread. Inside containers, data.table, BLAS and arrow count host CPUs, not the container's quota; duckdb follows the quota.

## Getting thread settings into workers

Environment variables set in `_targets.R` **before** workers start are inherited by crew and mirai workers:

| engine | set before start          | data.table threads in worker |
|:-------|:--------------------------|-----------------------------:|
| mirai  | none set                  |                            6 |
| crew   | none set                  |                            6 |
| mirai  | R_DATATABLE_NUM_THREADS=1 |                            1 |
| crew   | R_DATATABLE_NUM_THREADS=1 |                            1 |
| mirai  | OMP_NUM_THREADS=1         |                            1 |
| crew   | OMP_NUM_THREADS=1         |                            1 |
| mirai  | both = 1                  |                            1 |
| crew   | both = 1                  |                            1 |

Source: benchmark results `fastfns/b6_envworkers.csv` (run 2026-11-03). A variable set after a worker was already running did not reach it (worker saw <unset>).

- `R_DATATABLE_NUM_THREADS` set in `_targets.R` does **not** affect the main process (targets has already loaded data.table) or serial runs. Call `data.table::setDTthreads(n)` inside the function as well.
- OpenBLAS: the pthread build obeys `OPENBLAS_NUM_THREADS` and falls back to `OMP_NUM_THREADS`; the OpenMP build obeys only `OMP_NUM_THREADS`. Set both. At run time, `RhpcBLASctl::blas_set_num_threads()` works for the pthread build and `omp_set_num_threads()` for the OpenMP build; calling the wrong one does nothing (3 workers: 22 s with the wrong setter vs 2.9 s with the right one).
- duckdb: set `threads` and `memory_limit` per connection (`duckdb::duckdb(config = list(threads = "2", memory_limit = "2GB"))`).
- qs2: `tar_resources_qs(nthreads = 1L)` inside workers. arrow: `arrow::set_cpu_count(n)`.

A budget: threads per worker = cores available / workers, memory per worker ≤ available memory / (workers + 1).

## Worker start-up

Every crew worker is a fresh `Rscript` that runs the project `.Rprofile` and loads the packages in `tar_option_set(packages = )`. With the default long-lived workers this is paid once per worker: six heavy packages loaded globally cost about the same wall time as loading them only in the two targets that use them (3.6 s vs 3.5 s). With `tasks_max = 1` (a fresh worker per target) the same pipeline took 9.3 s and 6.7 s. Source: benchmark results `targets_mech/c2_startup.csv` (Darwin arm64, 12 cores, R 4.6.2; run 2026-11-03; `retrieval = "worker"`).

So:

- Keep workers alive (`tasks_max = Inf`, `seconds_idle` of a minute or more); recycle only to contain memory leaks.
- Attach in `tar_option_set(packages = )` only packages most targets use. Give a heavy package used by a few targets to those targets' `packages =` argument, or call it as `pkg::fn()`.
- Keep `.Rprofile` cheap; see `environment.md` (renv activation and checks added 470 ms per worker start in the benchmarks).
- `startup_cost.R` measures R, `.Rprofile` and per-package load times for your project.

## Traps

- **The main process loads the inputs of branches.** With the default `retrieval = "auto"`, a pattern that maps over an ordinary target gets all its inputs from the main process. A big table that the branches use but do not map over is read once per branch, one after the other, and sent to a worker, so more workers change little. Set `retrieval = "worker"` on the pattern, or let each branch read its part from a file (`shared-inputs.md`). `tar_dag.R` names such patterns. A pattern that maps over the big table itself is the opposite case: keep the default there (`branching.md`).
- **Nested parallel frameworks.** `mirai::daemons(n)` cannot be called from inside a mirai daemon[^12]. On a crew worker it does start, and so do a mizu pool, `purrr::in_parallel()` and `furrr`: each worker then has a pool of its own, and processes multiply (see "A parallel map inside one target"). Pick one level, or budget crew workers × inner workers.
- **Forking after OpenMP.** With the OpenMP build of OpenBLAS, `parallel::mclapply()` children hung when they called BLAS after the parent had used BLAS or data.table threads. crew, mirai and callr start fresh processes and are not affected.
- **Detached workers escape monitoring.** mirai daemons are not children of the process that started them; crew's local workers are children of the {targets} process. Measure the memory of a pipeline by the available memory of the system or by summing all R processes (`memory.md`), not by the session's own RSS.
- **`detectCores()` lies in containers** (reports host CPUs). Read the cgroup quota; `machine_profile.R` prints it, and `parallelly::availableCores()` respects it.
- More workers than the width of the graph only add memory and start-up.
- A worker that runs out of memory: a backup controller with fewer workers, and a memory log for each worker (`memory.md`).

[^1]: Source: <https://github.com/shikokuchuo/mizu/blob/b7d1330ec32faad22b15bdf77cf025c6a76b865a/README.md> (retrieved 2026-12-20; Lifecycle: experimental. The API is not yet stable and we may make changes in response to feedback.).

[^2]: Source: <https://github.com/shikokuchuo/mizu/blob/b7d1330ec32faad22b15bdf77cf025c6a76b865a/inst/skills/r-mizu/SKILL.md> (retrieved 2026-12-20; mizu has no remote launcher and cannot reach another host).

[^3]: Source: <https://github.com/shikokuchuo/mizu/blob/b7d1330ec32faad22b15bdf77cf025c6a76b865a/inst/skills/r-mizu/SKILL.md> (retrieved 2026-12-20; then workers claim contiguous ranges of elements from a shared cursor and balance by stealing).

[^4]: Source: <https://github.com/shikokuchuo/mizu/blob/b7d1330ec32faad22b15bdf77cf025c6a76b865a/README.md> (retrieved 2026-12-20; Parallel map of 2,000 ~10 µs tasks, 4 workers \| 5.0 ms \| 198 ms \| 40x).

[^5]: Source: <https://github.com/shikokuchuo/mizu/blob/b7d1330ec32faad22b15bdf77cf025c6a76b865a/inst/skills/r-mizu/SKILL.md> (retrieved 2026-12-20; large vectors and data frames arrive as zero-copy views instead of copies).

[^6]: Source: <https://github.com/shikokuchuo/mizu/blob/b7d1330ec32faad22b15bdf77cf025c6a76b865a/inst/skills/r-mizu/SKILL.md> (retrieved 2026-12-20; mirai fans out across nodes; a mizu pool inside each mirai daemon is ordinary R code).

[^7]: Source: <https://mirai.r-lib.org/reference/daemons.html> (retrieved 2026-12-22; An integer value instead initializes a stream per mirai, allowing reproducible results independent of which daemon evaluates it.).

[^8]: Source: <https://github.com/shikokuchuo/mizu/blob/b7d1330ec32faad22b15bdf77cf025c6a76b865a/inst/skills/r-mizu/SKILL.md> (retrieved 2026-12-20; Nothing from your session is visible and there is no automatic globals detection: what crosses is exactly what you name).

[^9]: Source: <https://github.com/shikokuchuo/mizu/blob/b7d1330ec32faad22b15bdf77cf025c6a76b865a/inst/skills/r-mizu/SKILL.md> (retrieved 2026-12-20; Stop every pool you create: in a function with `on.exit(mizu_pool_stop(p))`).

[^10]: Source: <https://github.com/shikokuchuo/mizu/blob/b7d1330ec32faad22b15bdf77cf025c6a76b865a/inst/skills/r-mizu/SKILL.md> (retrieved 2026-12-20; results are written straight into a shared output area).

[^11]: Source: <https://github.com/shikokuchuo/mizu/blob/b7d1330ec32faad22b15bdf77cf025c6a76b865a/vignettes/operations.qmd> (retrieved 2026-12-20; mizu requires Linux kernel 5.3 or later. ... Container runtimes set it to 64 MB by default. Use `docker run --shm-size=4g`).

[^12]: Source: <https://mirai.r-lib.org/articles/v01-reference.html> (retrieved 2026-11-03; via web search summary; purrr in_parallel docs https://purrr.tidyverse.org/reference/in_parallel.html).
