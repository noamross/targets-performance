---
name: targets-performance
description: "Diagnose and speed up R {targets} pipelines. Profiles the store (slow and large targets, time outside the commands), the build graph (critical path, predicted wall time per worker count), which part of big targets each reader uses, what an edit reruns, and the machine (cores, memory, container limits, BLAS). Then picks measured strategies: fast functions, vectorization, model fitting, query order, storage formats, shared inputs, memory, branching, crew workers, shorter edit loops, content-addressed stores, remote data, BLAS. Each comes with expected gain, risk to identical output and a regression check. Ships read-only scripts. Use when a targets pipeline is slow, runs out of memory, reruns too much, lives in several git branches or worktrees, or gains little from workers. Keywords: targets, tar_make, tar_meta, crew, mirai, mori, mizu, qs2, parquet, duckdb, collapse, data.table, Rfast, vectorize, lm, glm, glmnet, branching, tar_rep, CAS, worktree, cue, BLAS, renv, profiling, benchmark."
argument-hint: "[path to targets project] [goal, e.g. 'halve wall time' or 'fit in 16 GB']"
---

## Environment

- **Local agent with R** (Claude Code, Codex, Positron Assistant), on Linux, macOS or Windows: everything below. Read cores, memory and limits from `machine_profile.R`; never assume them. Scripts run with the project's R: `Rscript <skill>/scripts/<name>.R ...` from the project root, where `<skill>` is the directory holding this file.
- **claude.ai or no R**: read the references and reason from pasted `tar_meta()` / `tar_manifest()` output; give the user the script commands to run and interpret what they paste back. Do not invent outputs.

## The method

Find where a {targets} pipeline spends its time and memory, predict what each change will buy, and make only the changes the user approves, each checked for identical output. Work in this order. Write each prediction down before the run that tests it.

**a. Versions and machine.** `check_versions.R` (installed vs tested package versions; stale advice warnings) and `machine_profile.R` (cores and the container CPU quota, *available* memory, thread defaults per package, BLAS, OpenMP builds, shared memory (`/dev/shm` on Linux), disk, download tools).

**b. Profile what exists, read-only.** The scripts take the pipeline script and the store from the project's settings (`_targets.yaml`). For the graph they evaluate `_targets.R`, as every `tar_*()` function does: if its top level does more than define targets, read it first.
- `tar_profile.R`: slowest and largest targets, branch statistics, time spent outside the commands, big objects that many targets load.
- `tar_dag.R`: critical path, width, maximum useful speedup, predicted wall time per worker count (`workers=1,2,4`), patterns that make the main process load big inputs. `outdated=TRUE` looks only at what would rebuild now.
- `tar_partial.R`, if a big object has several readers: which columns and rows each reader uses, and the layout that fits.
- `tar_blast.R`, if the user edits and rebuilds often: how many targets an edit of each function can rerun.
- `startup_cost.R`: what each new worker pays for R, `.Rprofile` and packages.
- If one target dominates and its inside is unclear, profile its function on the stored input (recipe in `references/diagnose.md`). For several targets: `profile_pipeline.R out=<new folder outside the project> top=10` lists what it would run. Read the code of these targets and ask the user, then add `run=TRUE`, then `profile_summary.R <folder>/profiles`. **This runs pipeline code. Only the store is a copy; a file that the code writes is the real one.**

How to read the output: `references/diagnose.md`.

**c. Predict.** Before any build, benchmark or structural change, state expected wall time, peak memory and gain (formulas in `diagnose.md`). Afterwards compare and explain the gap; a gap usually reveals a hidden cost.

**d. Classify the bottleneck and pick strategies**: code inside a few targets, save/load, per-target overhead, missing or excessive parallelism, memory, remote I/O, start-up, BLAS, or too many reruns. Choose from the table below and read only the references you need. Consider two workloads: the full build, and the edit loop where a few small targets are revised and rerun many times. Start-up and per-target overhead are small in the first and can dominate the second, so keep them to a minimum (`diagnose.md`, `iteration.md`).

**e. Benchmark on subsets.** `tar_read()` real inputs, subset, `bench::mark()`; report ratios; check `identical(old, new)` on the full input before adopting (`diagnose.md`).

**f. Regression check.** `tar_snapshot.R save <dir> store=_targets <names>` before; after the approved rebuild, `tar_snapshot.R compare <dir>` (exit 1 on any difference in data; environments inside models, plots and closures are ignored). Trace differences to rows.

**g. Propose, ranked by gain × exactness × risk.** For each: target(s), file:line, measured speedup on a subset, predicted pipeline gain for the full build and for a typical small rebuild, whether output stays identical (or why a tolerance is acceptable), what could break. The user picks.

**h. Implement** the chosen changes one at a time, re-check identity, and record each change, its check and its result in the project's decisions log (e.g. `docs/decisions.md`).

## Questions for the user

Parallel advice depends on where the pipeline runs, and storage advice on how the code is worked on. Ask in one batch what the project does not already answer:
- Where does it run: laptop, CI runner, shared server, container or cluster? Several of these?
- How many cores and how much memory may it use, and is the machine shared?
- Is there a worker-count convention (e.g. an `NPROC` environment variable), and should the default stay serial?
- Are some hosts rate-limited (one worker each)?
- How often do you rebuild after a small edit? Do you switch git branches or use worktrees (`iteration.md`)?

Then size workers × threads ≤ allowed cores and workers × peak per worker ≤ available memory (`parallelism.md`, `memory.md`).

## Symptom → strategy → reference

| Symptom (from step b) | Strategies | Reference |
|---|---|---|
| A few targets dominate; profile shows grouped stats, sort, unique, table, joins | collapse/data.table/kit/Rfast swaps; precomputed groupings | `fast-functions.md` |
| `lapply`/`map`/`apply`/`mapply`/`do.call(rbind)`/`Reduce` in profiles (R-level loops) | vectorized equivalents, one bind, row functions, compiled loops | `vectorization.md` |
| Long text, many regexes or terms; `gsub`/`grepl`/`stri_*` in profiles | fixed prefilter, compute on unique values, lowercase once, charclass, compute once and share | `vectorization.md`, `case-study.md` |
| `lm`, `glm`, `gam`, `glmnet` or thousands of small fits in profiles | collapse identical rows and use weights, share work between fits, solver by shape of the data | `models.md` |
| Filters, joins, aggregates on big tables; big intermediate targets | filter/select early, aggregate before join, distinct first, filter upstream, let duckdb write big results | `query-order.md` |
| `read.csv`, `write.csv`, `as.Date` on text in profiles; a raw file that several targets read | `fread()`/`fwrite()`, column selection, one parquet copy, convert unique values | `storage-formats.md` |
| Much time outside the commands; big `rds` targets | `format = "qs"`, qs2 threads, file targets | `storage-formats.md` |
| A big object with several readers, whole or in part; slice targets; branches that filter one table | one parquet file, one file per key, shared memory (mori), `retrieval = "worker"` | `shared-inputs.md` |
| Large targets that hold fitted models, ggplots or other objects that capture their environment; prediction branches or reports slow to load them | small fitting and plotting functions, clean formula environment, `model = FALSE`, `butcher`; store plot data and draw plots at the last step (report chunk or `format = "file"` image) | `storage-formats.md` |
| Rasters, tensors, connections and other objects that cannot be saved as they are | a file or a format made for them | `storage-formats.md` |
| Small edits rerun a lot or take long; several versions of the code (branches, worktrees); code edits repeat a fetch | edit-loop commands, fewer dependencies, cues, content-addressed store with committed metadata | `iteration.md` |
| Many tiny branches; wall ≫ work | batch (`tar_rep`, `tar_group_count`), fewer bigger branches, `deployment = "main"` | `branching.md` |
| Adding/removing branches at all | weigh organization and incremental caching first | `branching.md` |
| Idle cores; wide DAG; speedup bound well above 1 | crew sized by env var; threads in a single bottleneck target | `parallelism.md` |
| One target is a long R-level loop over independent elements that cannot be vectorized; cores idle | parallel map inside the target: chunked mirai or a mizu pool, shared inputs, seed and a fixed number of chunks for random numbers | `parallelism.md` |
| Parallel run slower than predicted | main process loading the inputs of branches, oversubscription, thread env vars, start-up, dispatch floor | `parallelism.md`, `branching.md` |
| Killed / swapping / OOM; big object × many workers | memory budget, retrieval settings, partial reads, fewer workers for heavy targets, backup controller | `memory.md` |
| Remote parquet or many downloads; one duckdb file used by several workers | projection, partitions, sorted row groups, duckdb caches, one connection per process, download vs range read, parallel downloads, per-host controllers, read-only opens | `remote-data.md` |
| `%*%`, `solve`, `lm.fit`, `La_*` in profiles; every worker slow to start; container limits | BLAS and its threads (OpenBLAS on Linux and Windows, MKL on Linux, Accelerate on macOS), OpenMP builds, `.Rprofile`/renv, package placement, upgrades | `environment.md` |
| A result changes from run to run without a change in code or data | `ORDER BY`, exact sums, seeds with fixed chunks | `query-order.md`, `parallelism.md` |
| Where a number came from; whether it holds on this machine | machines, versions, how far results carry over | `benchmarks.md`; for single rows search `benchmarks-full.md`, never read it whole |

Every reference opens with when it matters and ends with traps. Numbers in them are generated from the benchmark results; quote them as "in the skill's benchmarks", never as guarantees. Single numbers come from one local machine, usually an Apple Silicon Mac. Ranges ("CI") come from GitHub Actions runners on Linux, macOS and Windows (x64 and arm64, several BLAS libraries). A big advantage nearly always holds elsewhere, a small one often does not: `benchmarks.md` says how often. Tell the user which platform a number came from when theirs differs. Result files cited as `<topic>/<file>.csv` are in the skill's source repository under `bench/`, not in the installed skill.

## Guardrails

- **Never run `tar_make()` without approval** in a pipeline that has deploy, upload or other side-effect targets (e.g. `*_deployed`, writes outside the store). Build named targets after checking `tar_outdated(names = )`. Profiling and benchmarking use `tar_read()` and copies.
- `profile_pipeline.R run=TRUE` and any rebuild run pipeline code: ask first. The script leaves out targets that look as if they write files, tables or to a server, by the names of the functions they reach. It cannot see what functions of packages do: read the code of the listed targets.
- `trust=TRUE` and `TAR_ASK=false` run code that the store holds: ask first, and only for a store that the user trusts.
- Never delete or `tar_destroy()` a store, never `tar_prune()` or `tar_repository_cas_local_gc()` without asking. Stores can hold snapshots that cannot be recreated, and a shared content-addressed store holds the results of other checkouts.
- Ask before installing or upgrading packages (duckdb: 2.0.1 or later, not 2.0.0), switching BLAS, upgrading R, or changing lock files. These affect other projects and can change numerical results.
- Size by **available** memory, not physical RAM; other processes share the machine. Run one heavy benchmark at a time, on subsets, in a scratch directory outside the project.
- Propose; the user picks. Report every intended output change (text normalization, binned predictors, another picture) separately from pure speedups.
- Keep scratch stores and scripts out of the repo.

## Subagents

Delegate when the work is large; give each subagent only its step's context. Name the tier as well as the model, since names change.

| Step | Tier | Effort |
|---|---|---|
| Run the read-only scripts and collect outputs (a, b) | small, fast model | low |
| Sweep code for patterns from a reference (e.g. `do.call(rbind`, `apply(`, rds formats) | small, fast model | low |
| Mechanical edits the user approved (format switches, namespacing, package moves) | small, fast model | low |
| Benchmark a candidate rewrite on a subset and check identity (e) | current model | medium |
| Predict, classify, rank and propose (c, d, g); review identity arguments | current model | default |

A profiling subagent's brief: read-only, never `tar_make()`, timings from `tar_meta()` and the scripts, benchmarks on `tar_read()` subsets in a scratch directory, return findings with file:line, measured speedup and output-identity risk.

## Keeping this skill current

`check_versions.R` tells you when the installed packages are newer than those that the numbers come from. First update the plugin. If the newest version is still behind, tell the user, and check the NEWS of the packages that matter. The source repository, <https://github.com/noamross/r-cloud-pipelines>, reruns the benchmarks and regenerates `tested-versions.csv`, `format-throughput.csv` and the references. Fix the skill there, not in an installed copy.
