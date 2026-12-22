# Operation order: do less work, earlier


**When this matters.** A target filters, joins, aggregates or sorts a large table and spends its time on rows or columns it later drops; or big intermediate targets are cached only to be filtered downstream. Database optimizers reorder such work automatically. dplyr, data.table and base R run your steps in the order written.

## The rules

1.  **Filter early** (predicate pushdown): filter before an expensive `mutate()`, before joins, before per-row functions.
2.  **Select early** (projection pushdown): keep only needed columns, especially before joins and before saving.
3.  **Aggregate before joining** when the join only adds labels to a summary.
4.  **Filter with a semi-join** (or filter the small table) before an expensive join.
5.  **Deduplicate before costly per-row work**: run `distinct()` / `unique()` on the inputs of an expensive function, compute, then join or `match()` back (`vectorization.md`).
6.  **Sort last.** Intermediate results need no sort. A result that a target stores needs a fixed order (see "A stored SQL result must be the same on every run").
7.  **Avoid wide intermediates**: do not join everything into one wide table "just in case".

## Measured: wrong order vs right order

Ratio = time with the expensive step first / time with the cheap reduction first. 2e6 rows; every variant returned the same result.

| pipeline | dplyr | data.table | duckplyr | dbplyr + duckdb |
|:---|:---|:---|:---|:---|
| regex `mutate()` then `filter()` (5% kept) | 15x | 16x | 1.2x | 1.0x |
| join then filter on a fact column (1% kept) | 8.3x | 19x | 1.0x | 0.93x |
| join then filter on a dimension column | 3.3x | 7.8x | 1.1x | 0.93x |
| join then aggregate (vs aggregate then join) | 4.0x | 11x | 1.3x | 1.0x |
| `arrange()` first (vs last) | 3.3x | 2.8x | 2.0x | 1.0x |
| regex on all rows then `distinct()` (vs distinct first) | 30x | 15x | 3.5x | 2.2x |

Source: benchmark results `remote/ordering.csv` (Darwin arm64, 12 cores, R 4.6.2; run 2026-11-03). dplyr and data.table ran in memory; duckplyr and dbplyr read the same table from a local parquet file. All 49 of 49 variants matched the reference result.

What the optimizer does and does not do:

- DuckDB (via duckplyr or dbplyr) **pushed filters and column selection into the parquet scan** and below joins, so the bad order cost almost nothing. `EXPLAIN` shows it: `Read Parquet ... Projections: id, txt; Filters: x > 0.95` under the projection, and the filter below the hash join.
- It did **not** fix `arrange()` placed early (duckplyr), and it did **not** move `distinct()` ahead of an expensive expression. Write sort-last and distinct-first by hand, even for duckdb.
- dplyr and data.table never reorder. Their bad orders were the slowest of all.

## In a pipeline: filter in the upstream target

The cache is part of the cost. A target that stores the full table makes every downstream target load the full table. Putting the filter and the column selection in the upstream target shrank this table's store size:

| stored                     | in memory | qs2    | parquet |
|:---------------------------|:----------|:-------|:--------|
| full                       | 224 MB    | 46 MB  | 69 MB   |
| 3 cols                     | 31 MB     | 13 MB  | 23 MB   |
| filtered 5% rows, all cols | 13 MB     | 2.5 MB | 3.4 MB  |
| filtered 5% + 3 cols       | 1.9 MB    | 0.9 MB | 1.1 MB  |
| filtered 1% + 3 cols       | 0.4 MB    | 0.2 MB | 0.2 MB  |

Source: benchmark results `remote/ordering_store_size.csv` (run 2026-11-03).

Smaller stored targets save write time, every downstream load, memory per worker, and the hidden I/O `tar_profile.R` reports. Split a "clean everything" target into a filtered, selected core plus separate targets for the rarely used columns.

## A stored SQL result must be the same on every run

A target whose value differs in row order or in the last digits counts as changed: everything downstream reruns, and `tar_snapshot.R compare` reports a difference that no edit caused. duckdb returns rows in any order without `ORDER BY`[^1], and several threads add up decimal numbers in a different order each time[^2]. Distinct results in repeated runs of one query:

| query | different results | largest difference |
|:---|:---|:---|
| `GROUP BY k`, no `ORDER BY` | 8 in 8 runs |  |
| `GROUP BY k`, `ORDER BY k` | 1 in 8 runs |  |
| `sum(x)`, with `ORDER BY` | 8 in 8 runs | 1e-09 |
| `avg(x)`, with `ORDER BY` | 8 in 8 runs | 5e-13 |
| `round(sum(x), 6)`, with `ORDER BY` | 6 in 8 runs | 1e-06 |
| `fsum(x)`, with `ORDER BY` | 1 in 8 runs |  |
| `favg(x)`, with `ORDER BY` | 1 in 8 runs |  |
| `sum(x::DECIMAL(18,6))`, with `ORDER BY` | 1 in 8 runs |  |
| `stddev(x)`, with `ORDER BY` | 8 in 8 runs | 4e-13 |
| `count(*)`, with `ORDER BY` | 1 in 8 runs |  |
| `sum(x), 1 thread`, with `ORDER BY` | 1 in 8 runs |  |
| `stddev(x), 1 thread`, with `ORDER BY` | 1 in 8 runs |  |

Source: benchmark results `repeatable/runs.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-22; not run on the CI platforms). 8,000,000 rows, 4 threads where the table does not say 1.

- End every stored query with `ORDER BY` over columns that identify a row.
- For sums and averages of decimal numbers use `fsum()` and `favg()`[^3], a sum of `DECIMAL` values (exact: money, counts) or one thread (`SET threads = 1`), which is also the way for `stddev()` and other statistics that have no exact version. `round()` is no cure: some values lie next to a rounding boundary.
- A few equal runs prove nothing: on small tables the difference rarely shows.
- The same holds for `collapse::fsum(x, nthreads = )` on one long vector: its last digits depend on the number of threads (3 results in 6 runs with 1, 2 and 4 threads).

## Let duckdb write a big result

When a query makes a big table, the rows need not pass through R. Let duckdb write the parquet file and return its path from a `format = "file"` target:

``` r
write_query <- function(input, output) {
  dir.create(dirname(output), showWarnings = FALSE, recursive = TRUE)
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  sql <- "COPY (SELECT id, x + y AS z FROM '%s' ORDER BY id) TO '%s' (FORMAT parquet)"
  DBI::dbExecute(con, sprintf(sql, input, output))
  output
}
tar_target(result, write_query(big_file, "data/result.parquet"), format = "file")  # big_file: an upstream file target
```

| how the result is stored | 2,500,000 rows of result | 50,000 rows of result |
|:---|:---|:---|
| dbGetQuery(), then nanoparquet::write_parquet() | 510 ms | 62 ms |
| dbGetQuery(), then arrow::write_parquet() | 517 ms | 65 ms |
| dbGetQuery(), then qs2::qs_save() | 435 ms | 59 ms |
| COPY (...) TO, duckdb writes the file | 124 ms | 60 ms |
| COPY (...) TO, all on 1 thread | 385 ms | 153 ms |
| dbGetQuery(), then nanoparquet, all on 1 thread | 502 ms | 160 ms |

Source: benchmark results `remote/copy.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-22; not run on the CI platforms). Up to 4 threads where the table does not say 1.

Much of the gain is threads: with one thread everywhere it was 1.3x. A small result gains nothing. R never holds the rows, so memory falls too. Pass the input path as an argument: a path that stands only inside the SQL text is no dependency for {targets}. Later targets then read the parts they need (`shared-inputs.md`).

## Hand-ordering vs letting duckdb order

- Rewriting a dplyr pipeline in the right order keeps the output identical and needs no new dependency. Do this first.
- Running it through duckdb (`duckplyr::as_duckdb_tibble()`, or dbplyr on a duckdb connection) also gets pushdown for free, and pays most for data that already live in parquet or a database (`remote-data.md`).
- `library(duckplyr)` replaces dplyr verbs for **all** data frames in the session. To keep it local, do not attach it: `duckplyr::as_duckdb_tibble(d)`, then ordinary dplyr verbs.
- duckplyr optimizes only functions it can translate. `gsub()`, `sub()` and `grepl()` translated; `toupper()`, `nchar()`, `paste0()`, `substr()` and `stringr::str_replace_all()` did not. With `prudence = "stingy"` that is an error; with the default it silently falls back to dplyr, without the optimizer. dbplyr translates `str_replace_all()`/`str_detect()` but passes `gsub()` through to SQL, where it fails.

## How to check

``` r
identical(arrange(old_pipeline(x), id), arrange(new_pipeline(x), id))
bench::mark(old_pipeline(x), new_pipeline(x), check = FALSE)
dplyr::explain(lazy_query)      # duckplyr / dbplyr: look for Filters and Projections in the scan
```

## Traps

- A filter moved before a join changes results if it tests a column the join creates or fills (e.g. `NA` from a left join). Check that the filter uses only columns that exist before the join with the same values.
- Moving `distinct()` earlier is exact only if the expensive function is element-wise and pure.
- Sorting differences: grouped results may come back in a different order; compare after sorting, and store them sorted.
- An early `select()` that drops a column a later step needs fails loudly, which is fine; one that drops an ID column needed to join back fails silently in logic. Keep keys.

[^1]: Source: <https://duckdb.org/docs/2.0/sql/dialect/order_preservation.html> (retrieved 2026-12-22; The following operations do not guarantee that the row order is preserved: (list includes JOIN and GROUP BY)).

[^2]: Source: <https://duckdb.org/docs/2.0/sql/functions/aggregates.html> (retrieved 2026-12-22; The floating-point versions of this function are affected by ordering.).

[^3]: Source: <https://duckdb.org/docs/2.0/sql/functions/aggregates.html> (retrieved 2026-12-22; Calculates the sum using a more accurate floating point summation (Kahan Sum).).
