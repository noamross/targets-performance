# Storage formats


**When this matters.** `tar_profile.R` shows big targets in `rds` format, much time outside the commands, or big objects read by many targets. Saving and loading are hidden costs: `tar_meta()$seconds` times the command only. In a test the save of a 53 MB target showed 0 s in `tar_meta()` while `tar_make()` took 1.2 s.

## The default: `format = "qs"`

Since targets 1.9, `format = "qs"` uses qs2. It stores any R object and is much faster than the default `rds` (gzip):

| object | rds gzip write | qs2 1 thread | qs2 4 threads | rds / qs2 4t | same on CI (platforms) | read rds | read qs2 1t | MB rds / qs2 |
|:---|:---|:---|:---|:---|:---|:---|:---|:---|
| numeric data frame, 1e7 x 10 | 24 s | 1.2 s | 395 ms | 61x | 12x to 42x (7) | 1.3 s | 436 ms | 408 / 376 |
| character-heavy tibble, 1e6 rows | 19 s | 3.2 s | 900 ms | 21x | 11x to 15x (7) | 3.2 s | 1.9 s | 292 / 251 |

Source: benchmark results `storage/storage.csv` (Darwin arm64, 12 cores, R 4.6.2/4.6.1; run 2026-11-02, 2026-11-03, 2026-12-20). The CI platforms wrote smaller tables (2.5e6 and 1e5 rows).

Inside a pipeline the same holds: saving a 61 MB text table took 4.4 s as `rds`, 1.2 s as `qs` and 623 ms with `tar_resources_qs(nthreads = 4L)`. Every load pays the read side of this too, once per downstream target under worker retrieval (`branching.md`, `memory.md`).

**Threads.** qs2 threads help big flat buffers and hurt small ones. On a list of 1e5 small data frames, reading with 4 threads took 331 ms vs 108 ms with 1. Use `tar_resources_qs(nthreads = 4L)` on the few big targets when cores are free, and `1L` inside parallel workers (see `parallelism.md`); {targets} stops at a number without the `L`. Multi-threaded qs2 needs a build with TBB (Intel's Threading Building Blocks library, which RcppParallel provides); without it, it warns and uses 1 thread.

**Compression.** Random doubles barely compress (matrix of 191 MB uncompressed vs 168 MB in qs2). Compression level is rarely worth tuning.

## What each format loses

`identical()` after a round trip, by object feature:

| feature | rds | qs2 | rws | zap | qd | nanoparquet | arrow | duckdb |
|:---|:---|:---|:---|:---|:---|:---|:---|:---|
| df_rownames_attrs | identical | identical | identical | identical | identical | lossy | lossy | lossy |
| tibble | identical | identical | identical | identical | identical | lossy | identical | lossy |
| list_col | identical | identical | identical | identical | identical | ERROR | ERROR | ERROR |
| grouped_df | identical | identical | identical | identical | identical | lossy | identical | lossy |
| difftime_cplx_raw | identical | identical | identical | identical | identical | ERROR | ERROR | ERROR |
| named_list | identical | identical | identical | identical | identical | ERROR | ERROR | lossy |
| s4_object | identical | identical | identical | identical | lossy | ERROR | ERROR | ERROR |
| formula | identical | identical | identical | identical | lossy | ERROR | ERROR | ERROR |
| closure | identical | identical | identical | identical | lossy | ERROR | ERROR | ERROR |
| environment | lossy | lossy | lossy | lossy | lossy | ERROR | ERROR | ERROR |

Source: benchmark results `storage/fidelity.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-20). "lossy" = round trip not identical (class, row names, attributes or types changed); `ERROR` = cannot store.

- **qd** (`qs2::qd_save()`) replaces functions, environments, formulas and S4 objects with `NULL` (one warning per object type and session), so a fitted model loses its closure and its environment. Numbers are not faster than with `qs_save()` (1.2 s and 1.2 s for the numeric table). Text columns are read lazily since qs2 0.4.0[^1], which the README calls about 10x faster[^2]; 0.5.0 removed most of the extra time that 0.4.0 needed for many short vectors[^3]. On 9 CI platforms (qs2 0.5.0) a lazy read of a text table was 1.0x to 2.3x faster than a full one, but reading and then using every text was not (0.85x to 1.0x). It pays only if most of the text is never used; then a parquet file read with `col_select` is simpler.
- **zap** (GitHub only, needs R ≥ 4.5; its current release needed a patch to build on R 4.6) round-trips everything qs2 does with slightly smaller files; keep it experimental.
- **fst** failed to load on the macOS test machine (OpenMP symbol missing); no numbers.
- **Tables as parquet**: nanoparquet and duckdb drop row names, attributes and classes such as `grouped_df`; arrow keeps them for tibbles and turns a plain data frame into a tibble. No parquet writer here could store a list column of data frames.

Column types, one column of each written and read back. `rds` and `qs` keep all of them:

| column type | nanoparquet | arrow | duckdb | CSV with data.table | CSV with readr |
|:---|:---|:---|:---|:---|:---|
| whole numbers (integer) | kept | kept | kept | kept | **becomes numeric** |
| decimal numbers | kept | kept | kept | same values; the last digits can differ | kept |
| text | kept | kept | kept | kept | **empty text becomes missing** |
| factor | kept | kept | **becomes character** | **becomes character** | **becomes character** |
| ordered factor | **becomes factor** | kept | **becomes character** | **becomes character** | **becomes character** |
| date | same values; stored as integer, not double | kept | kept | **becomes IDate** | kept |
| date-time, UTC | kept | kept | kept | kept | **fractions of a second lost** |
| date-time, other time zone | **same instant, time zone becomes UTC** | kept | **same instant, time zone becomes UTC** | **same instant, time zone becomes UTC** | **same instant, time zone becomes UTC** |
| duration (difftime) | same values; unit becomes secs | same values; unit becomes secs | same values; unit becomes secs | **becomes numeric** | **becomes numeric** |
| 64-bit whole number (bit64) | **becomes numeric** | kept | **becomes numeric** | kept | **becomes numeric** |
| list of vectors | kept | **becomes arrow_list** | kept | **becomes character** | **becomes logical** |
| column with a label attribute | **attribute lost: label** | kept | **attribute lost: label** | **attribute lost: label** | **attribute lost: label** |

Source: benchmark results `storage/types.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-22). Dates stored as integers print the same and compare equal, but fail `identical()`. If a factor, a time zone or a 64-bit id matters downstream, use arrow or `"qs"`, or convert after reading.

## Models and plots: store less of them

A fitted model often carries more than the fit. A formula created inside a function keeps that function's whole frame alive (the data, intermediates), and the model stores its own copy of the model frame[^4]. All of it is serialized with the target, saved once and loaded by every downstream target that predicts from it. The benchmark fits an `lm` and a `glm` on 200000 rows inside a function that also holds the raw input, the prepared data and one scratch vector, then stores the fit five ways (qs2):

| how the fit is stored | lm file | glm file | lm read | glm read | predict() identical | summary() works | fitted() works |
|:---|:---|:---|:---|:---|:---|:---|:---|
| as fitted inside the function | 31 MB | 40 MB | 27.5 ms | 33.9 ms | yes | yes | yes |
| `butcher::axe_env(fit)` | 16 MB | 40 MB | 15.8 ms | 33.2 ms | yes | yes | yes |
| `butcher::butcher(fit)` | 15 MB | 32 MB | 13.8 ms | 27.8 ms | yes | no | no |
| formula built with a clean environment | 16 MB | 25 MB | 15.2 ms | 22.2 ms | yes | yes | yes |
| clean environment and `model = FALSE` | 9.4 MB | 19 MB | 12.0 ms | 19.4 ms | yes | yes | yes |

Source: benchmark results `storage/models.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-20).

- **The cheapest fix needs no package.** Build the formula with an environment that is not the function's frame, and the frame is not stored: the `lm` file fell from 31 MB to 16 MB, the same as `butcher::axe_env()`. Adding `model = FALSE` (the fit then holds no copy of the model frame) brought it to 9.4 MB, and `summary()`, `fitted()` and `residuals()` still worked. Two costs (checked with `lm` on R 4.6.1). Everything the formula and the `weights`, `subset` and `offset` arguments use must be a column of `data`: a variable local to the function is no longer found and the fit errors. And code that rebuilds the model frame later fails (`update()` and `model.frame()`: `object 'd' not found`), while `predict()` on new data and `anova()` still work; check what downstream targets call before dropping it. A `glm` with `model = FALSE` still keeps `$data` and `$y`, which is why it shrinks less.
- **`axe_env()` is not enough for every class.** On the `glm` it left the file at 40 MB (as fitted: 40 MB); full `butcher()` reached 32 MB, and the clean-environment fit 25 MB. Measure the result; do not assume.
- **`butcher()` changes what the target can do.** It removes the call, controls, training data, environments and fitted values[^5], adds a `butchered` class and lists what stopped working[^6]: here print() summary() fitted() for `lm` and print() summary() fitted() residuals() for `glm`. `predict()` on new data stayed identical. That is an output change: report it as one, and expect `tar_snapshot.R compare` to flag the target.
- **Where butcher earns its place:** model classes whose constructor you do not control (its methods are per class[^7]; tidymodels workflows, xgboost and others were not benchmarked here), and `butcher::weigh(fit)` as a diagnostic that lists the size of each component of a stored model (see `diagnose.md`).

``` r
# R/fit_model.R: nothing but the fit reaches the store
fit_model <- function(raw) {
  d <- prepare(raw)
  f <- stats::as.formula("y ~ x1 + x2", env = globalenv())  # not this function's frame
  lm(f, data = d, model = FALSE)
}
```

In a pipeline:

- Compute what needs the full object (`summary()`, `broom::tidy()`, diagnostics, plots of residuals) in the function that fits, returned alongside the small object or as a list, and give prediction targets the small object.
- Butcher in the function that returns the target, never in a separate downstream target: that would store both the big and the small object.
- A list of models that share one data frame is a different problem; see the rws section below.

**ggplots and similar objects.** The same rule applies to any object that remembers where it was made: ggplots, closures from function factories, R6 objects, formulas, quosures. A ggplot stores its data and the environment it was created in. Built inside a function that also prepares the data, the plot's environment held `d`, `kind`, `raw`, `s`, `scratch` (the raw and prepared data, the summary, a scratch vector and an argument) in the benchmark, and all of it went to the store:

| what the target holds | bar chart of 5 group means | scatter of all rows | scatter: time to store | scatter: time to load |
|:---|:---|:---|:---|:---|
| ggplot built inside the data-preparation function | 15 MB | 29 MB | 109.2 ms | 51.6 ms |
| ggplot built by a small plotting function given only its data | 0.1 MB | 8.3 MB | 25.1 ms | 7.2 ms |
| plot data only; the plot is drawn at the last step | 0.2 kB | 2.7 MB | 5.8 ms | 1.5 ms |
| PNG file (`format = "file"`) | 9.2 kB | 0.2 MB | 1073.7 ms |  |

Source: benchmark results `storage/models.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-20). Same 200000 rows as the model benchmark. The layer data from `ggplot_build()` was identical for every stored plot, so the picture is the same. Timings are medians of a few runs on one machine: read the file sizes first.

- **Write a small plotting function and pass it only the data it draws.** The bar chart went from 15 MB to 0.1 MB. The scatter still weighed 8.3 MB for 2.7 MB of data, because the plot holds its data, and its mapping and layers hold the function's frame too.
- **Better: keep the plot out of the store and draw it at the last step.** Make the target the plot data (a summary, or only the plotted columns), and call the plotting function where the picture is consumed: in a chunk of the Quarto or R Markdown report (`plot_means(tar_read(group_means))`), or in a `format = "file"` target that writes the image. The store then holds 0.2 kB for the bar chart, and nothing downstream loads a plot object.
- **An image file target moves the drawing cost into the pipeline**: `ggsave()` of the scatter took 1.1 s for a 0.2 MB file. That is right when the image is the deliverable, and it is then rebuilt only when its data or the plotting function changes.
- Summarise or thin the data before plotting when the picture allows it; a ggplot target can never be smaller than the data it draws.
- **Hundreds of thousands of points** take seconds to draw. 500,000 points to a PNG file: `geom_point()` 2.6 s; `geom_point(shape = ".")` 772 ms; `geom_bin2d(bins = 200)` 270 ms; `geom_point()` on a sample of 20,000 152 ms. Each of these is a different picture, so report it as a changed output, not as a speed-up. Source: benchmark results `storage/plots.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-22).

``` r
# R/plot_means.R: a small function, called late
plot_means <- function(group_means) {
  ggplot2::ggplot(group_means, ggplot2::aes(g, y)) + ggplot2::geom_col()
}

# _targets.R: the store holds data and files, not plot objects
tar_target(group_means, summarise_groups(clean_data)),
tar_target(means_png, {
  ggplot2::ggsave("figures/means.png", plot_means(group_means), width = 6, height = 4, create.dir = TRUE)
  "figures/means.png"
}, format = "file"),
# report.qmd sources R/plot_means.R and calls plot_means(tar_read(group_means));
# extra_files reruns it when the plotting function changes
tarchetypes::tar_quarto(report, "report.qmd", extra_files = "R/plot_means.R")
```

## rws: shared data written once (experimental)

rws is a new serializer for any R object, like qs2. Its distinguishing feature: data shared between parts of an object is written once and is still shared after loading[^8], and with default compression identical copies are stored once too[^9]. Its README names lists of models or plots that each keep the same data frame as the case it is made for; the benchmark below uses the ideal form of that case (one data frame held by ten list elements), not real model objects. Same-run comparison with qs2 (1 and 4 threads; `rws_write()` has no thread setting[^10]):

| object | write qs2 1t | write qs2 4t | write rws | read qs2 1t | read qs2 4t | read rws | MB qs2 / rws |
|:---|:---|:---|:---|:---|:---|:---|:---|
| numeric data frame, 2.5e6 x 10 | 317 ms | 107 ms | 87 ms | 107 ms | 41 ms | 48 ms | 94.1 / 88.1 |
| text tibble, 1e5 rows (text drawn from 20,000 distinct strings) | 343 ms | 111 ms | 59 ms | 188 ms | 108 ms | 40 ms | 25.2 / 6.5 |
| list of 1e5 small data frames | 151 ms | 85 ms | 136 ms | 108 ms | 331 ms | 45 ms | 10.4 / 8.3 |
| lm fit + closure + environment | 165 ms | 67 ms | 130 ms | 82 ms | 38 ms | 21 ms | 86.7 / 39.9 |
| list of 10 elements holding the same 1e6 x 4 data frame | 364 ms | 155 ms | 20 ms | 173 ms | 82 ms | 29 ms | 210.4 / 21 |

Source: benchmark results `storage/storage.csv` (Darwin arm64, 12 cores, R 4.6.2/4.6.1; run 2026-11-02, 2026-11-03, 2026-12-20). rws rows and the qs2 rows beside them are from the 2026-12-20 run; the numeric and the text table are smaller than in the first table.

- **Shared data.** The list of 10 elements that hold one data frame took 21 MB on disk with rws and 210 MB with qs2 (267 MB as uncompressed rds), because qs2 and rds write the data frame once per element. Writing was 7.6x faster than qs2 with 4 threads and reading 2.8x faster.
- **Objects with nothing shared.** On the numeric data frame rws wrote in 87 ms against 107 ms for qs2 with 4 threads, with similar file sizes. The text table's small rws file probably reflects its repeated strings (20,000 distinct texts); text with few repeats was not tested.
- **Compression modes.** `compress = "fast"` gave the same size and speed as the default on the numeric table (85 ms); `"compact"` cost 24x the write time on the text table for 5.6 MB against 6.5 MB. Keep the default.
- **Round trips.** rws returned an `identical()` object for every feature in the table above that qs2 does.
- **On 7 CI platforms**, against qs2 with 4 threads: the shared list 1.9x to 17x faster to write and 1.8x to 12x to read, the text table 1.4x to 3.1x and 2.5x to 3.1x, the numeric table 0.23x to 2.5x and 0.62x to 1.3x.
- **In a pipeline** it needs a custom format. A 53 MB (as `qs`) text table was stored in 7.9 MB, built in 460 ms (`qs`: 1.2 s) and read back with `tar_read()` in 74 ms (`qs`: 383 ms). Source: benchmark results `storage/targets_store.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-20).

``` r
format_rws <- tar_format(
  read = function(path) rws::rws_read(path),
  write = function(object, path) rws::rws_write(object, path)
)
tar_target(fits, fit_all(data), format = format_rws)
```

Before proposing it:

- It is not on CRAN and its file format may still change, after which a newer rws may not read an existing store[^11][^12]. Use it only for targets that can be rebuilt, pin the installed commit, and expect one rebuild when rws is upgraded. Ask before installing.
- Scripts that read such a target need `TAR_ASK=false` (see Traps).

## Parquet: partial reads

Parquet pays when downstream targets need a few columns or rows of a big table. Reading a whole table is about as fast as with qs2 or faster (text table: arrow 525 ms, nanoparquet 1.6 s, qs2 1.9 s with 1 thread and 1.1 s with 4), but some types change (see above) and arrow needs more memory (below). The larger gains come from not reading:

| read | parquet partial | reader | full qs2 read, then subset |
|:---|:---|:---|:---|
| 2 of 10 columns | 18 ms | arrow `col_select` | 40 ms |
| 2 of 5 columns, text table | 764 µs | nanoparquet `col_select` | 168 ms |
| 1% of rows, file sorted by filter column | 10 ms | arrow `open_dataset() \|> filter()` | 55 ms |
| 1% of rows, unsorted file | 130 ms | duckdb `WHERE` | 55 ms |

Source: benchmark results `storage/storage.csv` (Darwin arm64, 12 cores, R 4.6.2/4.6.1; run 2026-11-02, 2026-11-03, 2026-12-20). Table of 2.5e6 rows x 10 columns; text table 1.5e5 rows.

Memory matters more than time. Peak RSS above baseline when reading 2 columns: nanoparquet 38 MB, arrow 98 MB, duckdb 120 MB, vs 235 MB for a full qs2 read. A full arrow read peaked at 390 MB vs 235 MB for qs2: arrow builds a Table, then converts. Source: benchmark results `storage/storage_rss.csv` (Darwin arm64, 12 cores, R 4.6.2; run 2026-11-03).

Row filters only skip data when the file is **sorted by the filter column** (row-group min/max statistics); on unsorted data every row group must be read. Sorted, duckdb was 7.6x faster than unsorted; on the unsorted file it took 1.3x to 3.5x as long as a full qs2 read on 9 CI platforms. Default row groups (122,880 rows) worked as well as 10,000; 1e6-row groups pruned less.

## Partial loads in a pipeline

`shared-inputs.md` says when to use a partial load and compares the layouts (one file, one file per key, shared memory, or leave it alone). The usual answer is a `format = "file"` target that writes one parquet file; the readers get its path as an ordinary argument. If the table has to stay in the targets store, read it there in place:

``` r
tar_target(big, make_big(), format = tarchetypes::tar_format_nanoparquet())
tar_target(
  two_cols,
  nanoparquet::read_parquet(
    tar_path_target(big, store = tar_path_store()),  # the symbol `big` declares the dependency; it is never evaluated
    col_select = c("x1", "x2")
  ),
  retrieval = "none"
)
```

For a 300 MB table this lowered the peak memory of the reader from 578 MB to 291 MB in a serial build. With 3 crew workers it was 764 MB, against 1.8 GB with worker retrieval and 4.5 GB with main retrieval. The `format = "file"` target gave the same 291 MB. Source: benchmark results `targets_mech/c9_partial.csv` (Darwin arm64, 12 cores, R 4.6.2; run 2026-11-03).

A qs2 target cannot be read partially: `retrieval = "none"` + `qs_read()` only moves the full read into the command.

## Text files

A table of 500,000 rows and 6 columns (24.9 MB as CSV):

| Replace | With | n | Speedup | CI: lowest to highest (platforms) | Trap |
|:---|:---|:---|:---|:---|:---|
| `read.csv(f)` | `data.table::fread(f)`, up to 4 threads | 5e5 | 20x | 12x to 19x (9) | returns a data.table (`data.table = FALSE`: data frame); dates become `IDate` |
| same | `data.table::fread(f)`, 1 thread | 5e5 | 13x | 8.5x to 12x (9) | for use inside parallel workers |
| same | `readr::read_csv(f)`, up to 4 threads | 5e5 | 7.7x | 4.4x to 7.5x (9) | empty text becomes `NA`; whole numbers become doubles |
| same, 2 of 6 columns | `data.table::fread(f, select = )`, up to 4 threads | 5e5 | 28x | 15x to 28x (9) |  |
| same, 2 of 6 columns | `nanoparquet::read_parquet(copy, col_select = )` | 5e5 | 30x | 26x to 43x (9) | needs a parquet copy; 1 thread |
| `write.csv(d, f)` | `data.table::fwrite(d, f)`, up to 4 threads | 5e5 | 21x | 6.1x to 73x (9) | last digits of decimals can differ; quotes only where needed |
| `as.Date(x)` on text | `u <- unique(x); as.Date(u)[match(x, u)]` | 5e5 | 109x | 11x to 111x (9) | pays when values repeat (1,500 distinct here) |

Source: benchmark results `textfiles/text.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-22).

- **More than one target reads the same raw file?** Convert it once, in a `format = "file"` target that writes a parquet copy, and let the others read their columns from the copy (`shared-inputs.md`). The copy also keeps the column types. A CSV file has none, so every reader guesses them again, and a guess can change when new rows arrive: name them (`colClasses =`, `col_types =`).
- The unique-value trick works for every slow function of a long vector with few distinct values (`vectorization.md`).

## Objects that live outside R

Rasters (`terra`), tensors, `xgboost` matrices, `xml2` documents and database connections are only usable in the session that made them[^13]: a plain format stores a pointer to memory that is gone. Store a file made for the object. One raster of 16,000,000 values (128 MB in memory), 8 readers that each need an eighth of its rows, 3 workers:

| layout | build everything | after editing every reader | peak memory |
|:---|:---|:---|:---|
| `terra::wrap()`, stored as `qs` | 6.6 s | 4.2 s | 2.8 GB |
| `geotargets::tar_terra_rast()` | 6.6 s | 4.8 s | 1.7 GB |
| same, `retrieval = "main"` | stopped | stopped | \> 4.3 GB |
| GeoTIFF as a `format = "file"` target | 5.8 s | 4.6 s | 1.7 GB |

Source: benchmark results `targets_mech/c15_rasters.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-22). "stopped": over the memory cap of the benchmark. After editing every reader, the GeoTIFF was 1.1x to 1.5x faster than `terra::wrap()` on 9 CI platforms, though not on the machine of the table. `geotargets::tar_terra_rast()` saves memory (`terra::wrap()` needed 1.5x to 1.9x as much), not time: it was slower than `terra::wrap()` on 6 of 8 platforms.

- Use `geotargets::tar_terra_rast()`, which writes and reads a file instead of the object[^14], or a GeoTIFF as a `format = "file"` target that each reader opens with `terra::rast(path)`. Either way, read only the window you need (`terra::values(r, row = , nrows = )`).
- `terra::wrap()` works, but copies the whole raster into the store and back into memory for every reader.
- Leave retrieval at the default, or `"worker"` for branches. With `retrieval = "main"` the main process reads the raster and sends a copy to each worker.
- `torch` tensors and models: `format = "torch"`. Everything else: `tar_format()` with functions that write the object to a file and read it back. Open connections inside the command.

## Choosing

| Object | Format |
|----|----|
| Anything (models, lists, closures, S4) | `"qs"`; more qs2 threads on big targets when cores are free |
| Big data frame, consumers need few columns or rows | one parquet file as a `format = "file"` target, sorted by the main filter column (`shared-inputs.md`); `tar_format_nanoparquet()` if it has to be in the store |
| Big data frame read whole | `"qs"`, which keeps every type; parquet if other tools read it, or if reading text takes most of the time |
| Raw CSV file that several targets read | one parquet copy, as a `format = "file"` target |
| Fitted models | `"qs"`, after keeping the function frame and the model frame out of the object (clean formula environment, `model = FALSE`, or `butcher`) |
| Plots (ggplot and similar) | store the plot data, and draw in the report or in a `format = "file"` image target; if a plot object must be a target, build it in a small function |
| Larger than available memory | `format = "file"` parquet (or a partitioned directory), read with duckdb with `memory_limit` set |
| List columns of data frames | `"qs"` (no parquet writer here could store them) |
| Rasters, tensors, other objects outside R | a file made for them (previous section) |
| Objects whose parts hold the same data (benchmarked on an ideal case only) | `"qs"`; an rws custom format where an experimental, GitHub-only dependency is acceptable and the target can be rebuilt |
| Lazy tables, connections, Arrow Datasets | never a target value; open them inside the command |
| Whole object used by many parallel readers | shared memory, `shared-inputs.md` |
| Several versions of the code or data, switched often | content-addressed storage, `iteration.md` |

Changing a target's format invalidates it and everything downstream once. `tar_format()` read/write functions must be self-contained (namespace every call, helpers inside the function).

## Traps

- **Custom formats ask for trust.** Since targets 1.12.1, `tar_read()`, `tar_load()` and `tar_workspace()` ask before they read a target whose format comes from `tar_format()` (`tarchetypes::tar_format_nanoparquet()` too) or that is in a content-addressed store. `Rscript` and CI cannot answer, so they stop unless `TAR_ASK=false` is set[^15]. Other targets in the same store read normally, the built-in `format = "parquet"` never asks, and a running pipeline never asks. Reports made by `tar_quarto()` or `tar_render()` are covered since tarchetypes 0.14.2[^16]; `quarto render` by hand is not. The skill's scripts take `trust=TRUE`. Set it only for a store that you trust: reading runs code that the store holds.
- `tar_meta()$seconds` excludes saving. `tar_profile.R` measures the time between commands after a serial build and estimates it otherwise.
- **nanoparquet's `compression = "zstd"` does not compress at its default level** (0.5.2): the text table took 866 MB, with its default codec snappy 430 MB. For zstd add `options = nanoparquet::parquet_options(compression_level = 3)`.
- `arrow::set_io_thread_count(1)` can hang reads; for single-threaded arrow use `set_cpu_count(1)` only. Single-threaded arrow reads were several times slower; nanoparquet is single-threaded by design and fast.
- Character tables use more memory once read than `object.size()` suggests (strings materialize); budget from the serialized size.
- `tar_path_target(big)` without `store = tar_path_store()` points to the default store even when `tar_make(store = )` uses another one. `tar_read()` inside a command errors. A hard-coded store path has no dependency edge.
- Parquet files cannot be appended (arrow). Cloud-store targets have no local file; use `format = "file"`.

[^1]: Source: <https://raw.githubusercontent.com/qsbase/qs2/main/ChangeLog> (retrieved 2026-12-20; Version 0.4.0 (2026-10-31): qdata reads strings as charport ALTREP vectors by default (`use_alt_rep = TRUE`), and saves strings through charport).

[^2]: Source: <https://raw.githubusercontent.com/qsbase/qs2/main/README.md> (retrieved 2026-12-20; `qd_read` returns strings as charport ALTREP vectors by default. Reading large character vectors is about 10x faster.).

[^3]: Source: <https://raw.githubusercontent.com/qsbase/qs2/main/ChangeLog> (retrieved 2026-12-20; qdata reads short character vectors (up to 256 strings) as charport `charpack` vectors when `use_alt_rep = TRUE`, which removes most of the 0.4.0 overhead for objects with many short character vectors ... Require charport (\>= 0.3.0)).

[^4]: Source: <https://github.com/tidymodels/butcher/blob/fd35471f9ac69d5c9309e69cba0160779be96ed9/README.md> (retrieved 2026-12-20; Heavy usage of formulas and closures that capture the enclosing environment in model training ... Lack of selectivity in the construction of the model object itself).

[^5]: Source: <https://github.com/tidymodels/butcher/blob/fd35471f9ac69d5c9309e69cba0160779be96ed9/README.md> (retrieved 2026-12-20; `axe_call()`: To remove the call object. `axe_ctrl()`: To remove controls associated with training. `axe_data()`: To remove the original training data. `axe_env()`: To remove environments. `axe_fitted()`: To remove fitted values. When you run `butcher()`, you execute all of these axing functions at once.).

[^6]: Source: <https://github.com/tidymodels/butcher/blob/fd35471f9ac69d5c9309e69cba0160779be96ed9/README.md> (retrieved 2026-12-20; append a butchered class to the current model object class(es) as well as a new attribute named `butcher_disabled` that lists any post-fit estimation functions that are disabled as a result).

[^7]: Source: <https://github.com/tidymodels/butcher/blob/fd35471f9ac69d5c9309e69cba0160779be96ed9/README.md> (retrieved 2026-12-20; Check out the `vignette("available-axe-methods")` to see butcher's current coverage.).

[^8]: Source: <https://github.com/kevinushey/rws/blob/b0b1bcc21101a05e2980bc4d1ea55e5d3cebf0ee/README.md> (retrieved 2026-12-20; rws writes shared data once. Base R's `save()` and `saveRDS()` write it again for every object that uses it, and loading their files gives each object its own copy.).

[^9]: Source: <https://github.com/kevinushey/rws/blob/b0b1bcc21101a05e2980bc4d1ea55e5d3cebf0ee/README.md> (retrieved 2026-12-20; With the default compression, rws also stores identical copies once, even when they don't share memory.).

[^10]: Source: <https://github.com/kevinushey/rws/blob/b0b1bcc21101a05e2980bc4d1ea55e5d3cebf0ee/R/rws.R> (retrieved 2026-12-20; rws_write \<- function(x, file, compress = TRUE); rws_read \<- function(file)).

[^11]: Source: <https://github.com/kevinushey/rws/blob/b0b1bcc21101a05e2980bc4d1ea55e5d3cebf0ee/README.md> (retrieved 2026-12-20; The file format may change before the first CRAN release, and a later build may not be able to read what you save now.).

[^12]: Source: <https://github.com/kevinushey/rws/blob/b0b1bcc21101a05e2980bc4d1ea55e5d3cebf0ee/README.md> (retrieved 2026-12-20; To install the development version from GitHub, you'll need a C compiler and the `remotes` package.).

[^13]: Source: <https://docs.ropensci.org/targets/reference/tar_format.html> (retrieved 2026-12-22; Examples of non-exportable R objects are Keras models, Torch objects, xgboost matrices, xml2 documents, rstan model objects, sparklyr data objects, and database connection objects).

[^14]: Source: <https://docs.ropensci.org/geotargets/reference/tar_terra_rast.html> (retrieved 2026-12-22; handle this issue by writing and reading the target as a geospatial file (specified by filetype) rather than saving the relevant object).

[^15]: Source: <https://github.com/ropensci/targets/blob/main/NEWS.md> (retrieved 2026-12-20; targets 1.12.1: Non-interactive scripts that read custom-format or CAS targets from outside the pipeline now need `TAR_ASK = "false"`. ... They never ask inside a running pipeline or during `R CMD check`. (Seen in CI run 49230096691, storage/s5_targets.R.)).

[^16]: Source: <https://raw.githubusercontent.com/ropensci/tarchetypes/main/NEWS.md> (retrieved 2026-12-20; temporarily set the `TAR_ASK` environment variable to `"false"` if `Sys.getenv("TAR_ASK")` is already `"false"` or `targets::tar_active()` is `TRUE` in the calling session).
