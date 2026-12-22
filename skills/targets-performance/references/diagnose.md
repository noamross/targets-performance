# Diagnose: read the profile, find hidden costs, predict


**When this matters.** Always, first. Before changing code, know where the time goes, what share of it any change could remove, and what you expect a change to do. The scripts below are read-only unless stated; they never build targets.

## The scripts, in order

| Step | Script | Answers |
|----|----|----|
| 1 | `check_versions.R` | Do installed versions match the ones this skill was tested with? |
| 2 | `machine_profile.R [dir]` | Cores, *available* memory, container limits, thread defaults, BLAS, OpenMP builds, `/dev/shm`, disk, CLI download tools |
| 3 | `tar_profile.R` | Slowest and largest targets, branch statistics, big objects with many readers, time spent outside the commands |
| 4 | `tar_dag.R [workers=1,2,4,8] [outdated=TRUE]` | Critical path, width, maximum useful speedup, predicted wall time per worker count, patterns that make the main process load big inputs |
| 5 | `tar_partial.R`, if step 3 shows big objects with several readers | Which columns and rows each reader uses, which targets only cut a slice, what layout fits |
| 6 | `tar_blast.R`, if the user edits and rebuilds often | How many targets an edit of each function can rerun |
| 7 | `startup_cost.R` | What each new worker pays: R, `.Rprofile`, packages |
| 8 | `profile_pipeline.R out=<dir> top=10` lists targets, `run=TRUE` runs them (ask first), then `profile_summary.R <dir>/profiles` | Where inside each slow target the time goes; functions slow across many targets |

Run them from the project root with the project's R (`Rscript path/to/scripts/<name>.R ...`). The pipeline script and the store come from the project's settings (`_targets.yaml`); `script=` and `store=` override them. Targets with a custom format or in a content-addressed store are read only with `trust=TRUE`, because reading them runs code that the store holds: ask the user first. The head of each script lists its other options; an option that it does not know stops it.

## Reading `tar_profile.R`

- **Top by seconds.** `tar_meta()` seconds time the command only. A target at 30% of total seconds caps any gain elsewhere at 70%.
- **Top by bytes.** Big objects cost save and load time and memory per reader.
- **Branched targets.** Many branches with tiny medians mean overhead dominates (`branching.md`). A pattern's total is the sum of its branches; with workers they overlap.
- **Time outside the commands.** After a build that ran one target at a time, the time stamps in the metadata show how long {targets} loaded inputs, saved values and did its own work, in total and for the worst targets. Where this is a large share, start with storage (`storage-formats.md`), not with the code. After a parallel build, or one with failed targets, it cannot be measured, and the script says so.
- **One real read** of each big object that is read three times or more: size on disk and in memory, seconds per read, number of loads. `downstream` counts direct downstream targets. `loads` counts every branch of a reader that does not map over the object, because each branch loads it again; with crew and the default retrieval the main process does these loads, one after the other. Next step: `tar_partial.R` and `shared-inputs.md`.
- **Estimate per target.** Save and load time from the stored bytes and the measured speed of each format (`format-throughput.csv`), for builds that could not be measured. It runs low for tables with much text.

Why the hidden part matters: saving a 61 MB table as `rds` took 4.4 s of `tar_make()` wall time while `tar_meta()` recorded 0 s. Throughput differs by format and object: for a numeric table, qs2 (1 thread) saved at 306 MB/s vs 17 MB/s for `rds`; for a character table 78 vs 15 MB/s. Source: benchmark results `storage/targets_store.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-20).

A large target that holds a fitted model or a ggplot is often large for reasons other than the fit or the picture: a captured function frame or a copy of the data. `butcher::weigh(tar_read(fit))` lists the size of each component (read-only; butcher is an extra package, so ask before installing). `storage-formats.md` has the fixes and what each one costs.

## Reading `tar_dag.R`

- **Max useful speedup = total seconds / critical path.** If it is 1.7x, no worker count beats 1.7x; the only lever is the critical path itself (speed up or split its slowest target). The first ratio lets the branches of a pattern run one after another. The second one ("with every dynamic branch in parallel") is the bound: branches run side by side, and in a chain of patterns each branch waits only for the one that it maps over.
- **Times** are those of the commands plus, after a serial build, the measured time outside them. After a parallel build that part is unknown, and the script says that it left it out.
- **"NOT parallel with crew"** names patterns whose inputs the main process loads once per branch. Expect a longer build than predicted until that is fixed (`branching.md`, `shared-inputs.md`).
- **Width by level** and **ideal-schedule concurrency**: how many targets could ever run at once. More workers than that only add memory.
- **Fan-out of big objects**: MB × direct downstream targets, the load cost parallel consumers will pay.
- **Predicted wall time** per worker count, from last build times: a simulated schedule that starts each ready target (or branch) on the next free worker, longest remaining chain first. `outdated=TRUE` predicts only what `tar_make()` would rebuild now. That is an upper limit, because a target that reruns and returns the same value stops the spread.

Calibrating `overhead=` (seconds added per dispatched task): from the benchmarks, per-target overhead was about 6.0 ms serial and 10.5 ms through a crew worker, and starting a crew worker cost roughly 1.0 s once per build. Source: benchmark results `targets_mech/c1_nproc.csv` (Darwin arm64, 12 cores, R 4.6.2; run 2026-11-03; `retrieval = "worker"`). Use `overhead=0.01` for crew builds of many small targets; add the start-up once.

`tar_partial.R` is explained in `shared-inputs.md`, `tar_blast.R` in `iteration.md`. Both read the code: check the functions before you act on a line.

## Two workloads: the full build and the edit loop

A pipeline is run two ways, and both need to be fast. The full build runs the whole graph once in a while. The edit loop runs `tar_make()` many times a day after a change to one function or a few small targets. Costs that are a rounding error in the first can be most of the wait in the second.

- **Fixed costs are paid on every run, whatever is outdated**: starting R, `.Rprofile` and renv, running `_targets.R` (its `library()` calls, `tar_source()`, any code at top level), checking every target against the store, and starting workers. In the benchmarks, starting a crew worker cost roughly 1.0 s per build and each dispatched target added about 6.0 ms serially or 10.5 ms through a crew worker. Source: benchmark results `targets_mech/c1_nproc.csv` (Darwin arm64, 12 cores, R 4.6.2; run 2026-11-03; `retrieval = "worker"`). With one quick target out of date among 942, a `tar_make()` with a crew controller took 1.9 s, with `use_crew = FALSE` 962 ms. Source: benchmark results `targets_mech/c13_edit_loop.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-22; not run on the CI platforms).
- **Measure the loop, not only the graph.** After a typical small edit, compare `tar_dag.R outdated=TRUE workers=1` (seconds of work to redo) with the wall time of the run. The difference is fixed cost. `startup_cost.R` splits it into R, `.Rprofile` and packages.
- **Keep the fixed cost to a minimum.** Cheap `.Rprofile` (`environment.md`); in `_targets.R` only define targets, with no data reads or computation at top level; attach globally only the packages most targets use, and give heavy, rarely used ones to the targets that need them (`packages =`); do not start workers for a rebuild that is a few quick targets (`tar_make(use_crew = FALSE)`; more in `iteration.md`).
- **Small, quick targets count.** Each one adds per-target overhead, a metadata check and a stored file on every run, and there are often hundreds. Merge trivial steps into the target that uses them, and batch tiny branches (`branching.md`).
- **Judge every proposal on both workloads.** Report the predicted gain for the full build and for a typical small rebuild. A change that speeds the whole graph (more workers, more branches, another heavy package, a shared-memory pool) can slow the edit loop; one that only trims start-up can matter more to the person iterating than a faster critical path.

## Predict before running

State expected numbers before every run, benchmark or structural change; compare afterwards and explain any gap. A gap is information: it usually points at a hidden cost or a wrong assumption.

| Prediction | From |
|----|----|
| Rebuild time of outdated targets | `tar_dag.R outdated=TRUE workers=1` |
| Wall time with N workers | `tar_dag.R workers=N overhead=<per-task overhead above>` + worker start-up |
| Peak memory | main + N × (largest inputs loaded + intermediates) per target; `tar_profile.R` bytes; compare with available memory (`memory.md`) |
| Benchmark run time | time the subset at small n, scale linearly (or by n log n for sorts), then multiply by iterations |
| Gain from a rewrite | target seconds × (1 − 1 / measured speedup on a subset) |

Typical reasons for a gap: save/load time (not in `tar_meta`), worker start-up, data shipped to workers under `retrieval = "main"`, thread oversubscription, a target whose last build time was from a different input size, other load on the machine, and a cold file or network cache.

## Classify the bottleneck

Match what the scripts and profiles show to the **symptom → strategy → reference** table in the skill's `SKILL.md` (step d). Keep that table as the single list; it names the profile functions (`lapply`, `gsub`, `%*%`, ...) that point to each bottleneck.

## Profile one function

When one target dominates, profile its function on the stored input. Nothing is built, and the store is only read:

``` r
options(keep.source = TRUE)      # for line numbers
targets::tar_load_globals()      # the project's functions and packages
x <- targets::tar_read(input)
f <- tempfile()
Rprof(f, interval = 0.01, line.profiling = TRUE, gc.profiling = TRUE)
invisible(slow_function(x))      # at least a second of work; repeat it if it is quicker
Rprof(NULL)
s <- summaryRprof(f, lines = "both")
head(s$by.total, 20)             # file and line (summaries.R#15) next to the functions they call
head(s$by.self, 10)              # where the time is spent in the end
```

`profvis::profvis(slow_function(x))` shows the same as a flame graph, for a person in an interactive session. `<GC>` high in `by.self` means memory: look for copies and growing objects (`memory.md`). C code called from R shows up as the R function that calls it. A function that writes somewhere does so here too: read it first.

## Benchmark on subsets

Do not rebuild the pipeline to test a rewrite. Load real inputs with `tar_read()`, take a subset large enough to be representative (most speedups depend on n: see the crossovers in `fast-functions.md`), and compare:

``` r
x <- targets::tar_read(input)[1:1e5, ]
bench::mark(old = old_fun(x), new = new_fun(x), check = FALSE, iterations = 10, filter_gc = FALSE)
identical(old_fun(x), new_fun(x))
```

Report ratios, not absolute times (other load on the machine shifts absolutes). Then check identity on the **full** real input: some traps (windowed regex, case folding, duplicate join keys) only appear at scale. `bench::mark()` also reports `mem_alloc`, the memory that each version allocates in R.

## Regression check

``` sh
Rscript scripts/tar_snapshot.R save /tmp/snap store=_targets target_a target_b   # before
# ... change code, rebuild the affected targets (with approval) ...
Rscript scripts/tar_snapshot.R compare /tmp/snap store=_targets                  # exit 1 if anything differs
```

`save` lists targets without a value (failed ones) and leaves them out. `compare` reports `identical()` per target and md5 changes of file targets, also of the files in a folder. Values that differ only in environments (formulas and terms in `lm`/`glm` fits, plots, closures) are reported as `EQUAL (environments differ)` and pass; data are still compared exactly. For a real difference it prints the first `waldo` differences. Trace any difference to rows (`which(a != b)`, `waldo::compare()`): in the case study this exposed a real data issue. File outputs that embed a timestamp (e.g. xlsx) always differ; compare their contents.

## Traps

- `tar_meta()` rows update only when a target completes; stale branch rows stay until `tar_prune()` (the scripts use each pattern's current children).
- Last build times reflect the last input size and machine load.
- `profile_pipeline.R run=TRUE` runs the listed targets on a copy of the store. Everything else is real: a file or table that their code writes is changed. It never runs file and URL targets or targets that are stored elsewhere (a content-addressed store, a bucket), and it leaves out targets whose code looks as if it writes files, tables or to a server, or calls system commands. The search knows names of functions, not what packages do inside. So read the code of the listed targets and get approval first.
