# One big object, many readers


**When this matters.** One object is loaded many times (`tar_profile.R` lists such objects), or a copy of it in every worker does not fit in memory. First find out how much of the object each reader uses. The layout follows from that, and the usual one, a single parquet file, also makes the pipeline shorter.

## Find out what each reader uses

`tar_partial.R` reads each big target once and lists its direct readers: how often each one loads the object, which columns it names, what share of the object these columns are, and any row filter. It then suggests a layout. It also lists *slice targets*, which only cut rows and columns out of a big target (`filter(trips, year == 2024)`) and which a partial read can replace. The counts come from the code; a `?` means that the code does not tell, and counts as all columns. Read the functions before you act on a line.

By hand (claude.ai, or no access to the store): in `tar_manifest()`, find the targets whose command names the object. For each one note the columns that its functions use, a row filter, the number of branches (each branch can load the object again) and the seconds of its own work. Ask the user for `system.time(x <- targets::tar_read(big))` and `object.size(x)`. Loads × seconds per load is the most that a better layout can save.

## Which layout

| What the readers do | Layout | What it costs |
|----|----|----|
| Little reading in total (a judgement, not a measurement: up to about 1 s) | leave it as it is |  |
| Each needs some columns or rows of a table | one parquet file as a `format = "file"` target; each reader takes its part from it | new data reruns every reader, also those whose part did not change |
| The same, but the readers are slow and new data touches few keys | one parquet file per key, or one branch per key | more targets |
| Each needs most of the object, or it is not a table; they run in parallel on one machine | shared memory (mori, below) | the object is loaded and shared again in every new session |
| The same, but the readers are quick | readers in the main process: `deployment = "main", retrieval = "main"` on the readers, `memory = "persistent"` on the object | they run one after the other |
| Many small jobs that need no cache of their own | one target with a pool of processes inside (`parallelism.md`) | any change reruns all of them |
| Each needs one part of a list or a model | store the parts as separate targets |  |

Prefer the first line that fits. One parquet file needs no branches, no slice targets and no stored chunks, and other tools can open it.

## Measured

A table of 1,200,000 rows and 12 columns, two of them text; 8 readers of 2 columns and 1 of 8 keys, each with 0.2 s of work; up to 3 workers. Seconds of `tar_make()`, and in parentheses how many targets ran:

| layout | build everything | edit all 8 readers | edit one reader | new data for one key | peak memory, first build |
|:---|:---|:---|:---|:---|:---|
| whole object, qs format | 7.0 s (9) | 4.8 s (8) | 2.7 s (1) | 6.6 s (9) | 1.8 GB |
| one parquet file, readers use nanoparquet | 4.5 s (9) | 2.6 s (8) | 2.0 s (1) | 4.4 s (9) | 1.4 GB |
| one parquet file, readers use duckdb | 4.4 s (9) | 2.5 s (8) | 2.0 s (1) | 4.3 s (9) | 1.3 GB |
| shared memory (mori) | 4.4 s (9) | 3.3 s (8) | 2.7 s (1) | 4.3 s (9) | 1.4 GB |
| tar_group branches | 6.5 s (9) | 3.8 s (8) | 2.9 s (1) | 5.2 s (2) | 1.8 GB |
| one parquet file per key | 5.0 s (17) | 2.4 s (8) | 1.8 s (1) | 3.9 s (3) | 1.3 GB |
| one target, inner pool (mizu) | 5.6 s (2) | 4.0 s (1) | 3.9 s (1) | 5.4 s (2) | 3.2 GB |

Source: benchmark results `targets_mech/c11_partial_readers.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-22).

- **One parquet file** beat the whole object in every step: 1.6x for the first build, 2.0x after editing the readers (1.6x to 1.9x and 1.5x to 2.5x on 9 CI platforms). nanoparquet (columns only) and duckdb (columns and rows) were about equal here.
- **One file per key** pays when data changes for a few keys and the readers are slow: 3 targets ran after new data for one key, against 9. With readers of 0.2 s that saved 391 ms.
- **`tar_group()` branches** rerun the fewest targets, but the whole table is still stored and loaded as one object first, and that slowed every step.
- **Shared memory** made the first build nearly as fast as parquet (1.0x to 1.3x as long on 8 CI platforms), but a rebuild of one reader has to load and share the whole object first (2.7 s against 2.0 s).

## One parquet file

``` r
write_big <- function(d, path) {
  dir.create(dirname(path), showWarnings = FALSE, recursive = TRUE)
  nanoparquet::write_parquet(d, path)
  path
}
read_part <- function(path, id) {
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  DBI::dbExecute(con, "SET threads = 1")  # the workers already use the cores
  DBI::dbGetQuery(con, "SELECT x1, x2 FROM read_parquet(?) WHERE key = ? ORDER BY id", params = list(path, id))
}
list(
  tar_target(big_file, write_big(make_big(), "data/big.parquet"), format = "file"),
  tar_target(total_a, colSums(read_part(big_file, "a"))),
  tar_target(cols, nanoparquet::read_parquet(big_file, col_select = c("x1", "x2")))
)
```

- Pass the path as an argument, so that {targets} sees the dependency. A path inside the SQL text is invisible to it.
- Sort the file by the column that the readers filter on (`storage-formats.md`). Check which column types survive: factors, time zones and 64-bit integers may not (`storage-formats.md`, "What each format loses").
- If a query makes the table, let duckdb write the file (`query-order.md`).
- Several versions of the code that share one file name overwrite each other's data (`iteration.md`).
- Keep a slice target if its parent often reruns without changing the slice: the slice then stops the rerun from spreading.

## Branches that each filter the same table

`tar_target(part, f(big[big$key == keys, ]), pattern = map(keys))` looks as if the workers read the table. They do not: `keys` is an ordinary target, so the default `retrieval = "auto"` acts as `"main"`, and the main process reads the **whole table once per branch** and sends it to a worker. 12 branches, 3 workers:

| setup | wall | peak memory | reads of the whole table |
|:---|:---|:---|---:|
| whole table, default retrieval | 16 s | 2.7 GB | 12 |
| whole table, retrieval = "worker" | 6.4 s | 1.3 GB | 12 |
| one parquet file, each branch reads its key | 2.8 s | 905 MB | 0 |

Source: benchmark results `targets_mech/c12_keys_filter.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-22). Tables with much text are slow to load and to send; for a purely numeric table expect less gain in time than in memory (`branching.md`, layout C). On 9 CI platforms, `retrieval = "worker"` was 1.9x to 2.6x and one parquet file 3.2x to 7.0x faster than the default.

The one-line fix is `retrieval = "worker"` on that pattern. Reading each key from one parquet file is better, because no process ever holds the whole table. `tar_partial.R` and `tar_dag.R` name such patterns.

## Shared memory with mori

[mori](https://cran.r-project.org/package=mori) puts one copy of an object in shared memory, and all workers on the machine map it. It suits objects that the readers use whole. Three workers, six readers of one matrix:

| layout | 100 MB, wall | 100 MB, peak memory | 300 MB, wall | 300 MB, peak memory |
|:---|:---|:---|:---|:---|
| worker retrieval (what `"auto"` does for ordinary targets) | 5.6 s | 1.9 GB | 7.6 s | 3.3 GB |
| main retrieval | 5.0 s | 3.1 GB | 7.7 s | 4.5 GB |
| mori (`format_qs_shared`) | 4.8 s | 1.8 GB | 6.3 s | 3.9 GB |

Source: benchmark results `targets_mech/c5_mori.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-23). Peak memory adds up all R processes and counts shared pages once per process, so it overstates mori.

- Time: on 8 CI platforms mori was 1.1x to 1.4x (100 MB) and 1.0x to 1.4x (300 MB) faster than worker retrieval, the default for such readers, and 1.1x to 1.2x and 1.1x to 3.3x faster than main retrieval.
- Memory: mori keeps one copy for all workers, but with few workers that saves little. With shared pages counted once, the 300 MB object took 2.2 GB with worker retrieval and 2.1 GB with mori on 3 workers, 4.2 GB and 3.4 GB on 6. Every worker also needs memory for its own work, and the main process holds several copies while it makes, shares and writes the object. Source: benchmark results `targets_mech/c5_mori_linux.csv` (Linux aarch64, 6 cores, R 4.6.2; run 2026-12-23; not run on the CI platforms).
- A second `tar_make()` with everything up to date ran 0 targets: the shared format does not invalidate anything downstream.

`scripts/formats.R` defines the formats. Copy the file into the project. Do not source it from the folder of the skill: {targets} compares the text of a format, so an update of the skill that changes it would rerun the targets that use it. A new default format reruns the whole pipeline once, slow or paid fetches included: write their current `format` into those targets first.

``` r
source("R/formats.R")                        # your copy of scripts/formats.R
tar_option_set(format = format_qs_unshared)   # every other target: safe to save shared columns
list(
  tar_target(big, mori::share(make_big()), format = format_qs_shared,
             memory = "persistent", deployment = "main", storage = "main", retrieval = "main"),
  tar_target(a, summarise_a(big), retrieval = "main"),  # the worker receives only the name of the region
  tar_target(b, summarise_b(big), retrieval = "main")
)
```

- `format_qs_shared` writes real data and shares it again on reading, so the store stays valid across sessions. When `big` is up to date and only readers run, it is read from disk and then shared: about twice the object at the peak, and slower than a plain read.
- `format_qs_unshared` copies shared vectors inside an object before saving. Make it the default format: `dplyr::mutate(big, z = 1)` keeps the untouched shared columns, and a plain writer would store only the name of the region.
- `format_parquet_shared` and `format_parquet_unshared` do the same with parquet.
- Since mori 0.3.0, subsetting a shared vector with `[` no longer copies all of it[^1].

Simpler alternatives, measured with a 100 MB object, 3 workers and 6 readers:

| layout | wall | peak memory |
|:---|:---|:---|
| shared format (above) | 4.7 s | 1.5 GB |
| no mori: object persistent, readers `deployment = "main", retrieval = "main"` | 7.6 s | 731 MB |
| no mori: `retrieval = "worker"` | 5.7 s | 1.5 GB |
| plain object, `marshal = mori::share` (not recommended: a full copy per dispatch) | 4.6 s | 1.9 GB |

Source: benchmark results `targets_mech/c5b_mori_marshal.csv` (Darwin arm64, 12 cores, R 4.6.2; run 2026-11-03; not run on the CI platforms). First repetition.

## Traps

- **Never return `mori::share()` from a target with a plain format.** qs2 and `saveRDS()` write only the name of the region (about 300 bytes)[^2]; a fresh session then fails with `mori: shared memory region not found`. With `cue = tar_cue("always")` that name is new on every run, so everything downstream rebuilds as well.
- Regions of mori 0.3 and 0.2 are incompatible: all processes that share an object on one machine need the same minor version[^3].
- mori works on one machine only. Readers cannot change a shared vector; changing it makes a private copy.
- `tar_format()` functions run on workers: keep helpers inside them and namespace every call, as in `formats.R`. Scripts that read such a target need `TAR_ASK=false` (`storage-formats.md`).
- Docker's default `/dev/shm` is 64 MB: `share()` of 100 MB failed with "cannot create region ... out of space" until the container ran with `--shm-size=1g`. Shared memory counts toward the container's limit.
- A crash can leave regions behind; `mori::prune_shared()` removes those of dead processes.
- Changing a target's format, or replacing it with a file target, reruns it and everything downstream once.

[^1]: Source: <https://raw.githubusercontent.com/cran/mori/HEAD/NEWS.md> (retrieved 2026-12-20; Fixed `[` subsetting of a shared vector materializing a full private copy (#59) ... `[` on shared atomic vectors is now as fast as on plain vectors (#60)).

[^2]: Source: <https://opensource.posit.co/blog/2026-04-23_mori-0-1-0/> (retrieved 2026-11-02; payload per daemon vs 200 MB).

[^3]: Source: <https://opensource.posit.co/blog/2026-12-16_mori-0-3-0/> (retrieved 2026-12-20; regions created by mori 0.3.0 are incompatible with those created by mori 0.2.x. Processes that share regions on one machine must run the same mori minor version.).
