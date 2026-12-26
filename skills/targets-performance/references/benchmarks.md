# Benchmarks: machines, versions, and how far results carry over


**When this matters.** To check where a number in another reference came from, or whether it holds on the user's machine. The other references cite the CSV of each number as `<topic>/<file>.csv`. `benchmarks-full.md` has every row of these files: search it for the task or the file name, never read it whole.

The CSVs, benchmark scripts and run logs are not shipped with the skill. They are in its source repository under `bench/<topic>/results/`. The same results, with plots, are at <https://noamross.github.io/r-cloud-pipelines/>.

## Machines

| machine       | cores | R            |
|:--------------|:------|:-------------|
| Darwin arm64  | 12    | 4.6.1, 4.6.2 |
| Linux aarch64 | 6, 12 | 4.6.2        |

Two local machines contributed most of the times that the other references quote. Evidence from other platforms is in "Cross-platform runs".

- **macOS (local):** Apple Silicon (arm64), with R's reference BLAS except where the BLAS benchmark switched to Accelerate. Other work ran on the machine at the same time; numbers are medians and should be read as ratios.
- **Linux (local container):** an ARM64 container (`rocker/r-ver` image, Ubuntu, in a Linux VM on the same Mac), run with explicit `--memory`, `--cpus` and `--shm-size` limits. The `cores` column is what the VM reports; the container's CPU quota was lower for the thread and BLAS runs. Not x86.
- Remote benchmarks used a home internet connection; seconds there are single runs, bytes exact.

## Package versions

Versions of the benchmark library (source repository `bench/rproj.toml`, lock file `bench/rproj.lock`), as recorded in `tested-versions.csv` (tested 2026-12-22 on R 4.6.1, aarch64-apple-darwin23):

| package     | version    | package    | version  |
|:------------|:-----------|:-----------|:---------|
| targets     | 1.12.1     | data.table | 1.18.6.1 |
| tarchetypes | 0.14.2     | kit        | 0.0.21   |
| crew        | 1.3.3      | Rfast      | 2.1.5.2  |
| mirai       | 2.7.4      | Rfast2     | 0.1.5.6  |
| mizu        | 0.1.1      | fastverse  | 0.3.4    |
| qs2         | 0.5.0      | fst        | 0.9.8    |
| mori        | 0.3.0      | stringi    | 1.8.9    |
| zap         | 0.1.1.9002 | vctrs      | 0.7.4    |
| rws         | 0.2.0      | purrr      | 1.3.0    |
| nanoparquet | 0.5.2      | dplyr      | 1.2.1    |
| arrow       | 26.0.1.1   | curl       | 8.3.0    |
| duckdb      | 2.0.1      | httr2      | 1.3.0    |
| duckplyr    | 1.2.2      | bench      | 1.1.4    |
| dbplyr      | 2.6.1      | butcher    | 0.4.0    |
| collapse    | 2.1.9      | ggplot2    | 4.0.5    |

The Linux container used P3M binaries of the same CRAN versions, except where its rows' `packages` column says otherwise (e.g. qs2 and mirai patch releases).

## Cross-platform runs (CI)

GitHub Actions runners (shared virtual machines; read ratios, not seconds). Imported from the `bench-results` branch by `bench/ci_results.R`.

| label | R | platform | BLAS | cores | scripts that failed | run |
|:---|:---|:---|:---|:---|---:|:---|
| linux-arm64 | 4.6.2 | aarch64-unknown-linux-gnu | openblas-pthread/libblas.so.3 | 4 | 0 | 2026-12-23 |
| linux-x64-devel | 4.7.0 | x86_64-pc-linux-gnu | openblas-pthread/libblas.so.3 | 4 | 0 | 2026-12-23 |
| linux-x64 | 4.6.2 | x86_64-pc-linux-gnu | openblas-pthread/libblas.so.3 | 4 | 0 | 2026-12-23 |
| macos-arm64-accelerate | 4.6.2 | aarch64-apple-darwin23 | A/libBLAS.dylib | 3 | 0 | 2026-12-23 |
| macos-arm64 | 4.6.2 | aarch64-apple-darwin23 | lib/libRblas.0.dylib | 3 | 0 | 2026-12-23 |
| macos-x64 | 4.6.2 | x86_64-apple-darwin20 | lib/libRblas.0.dylib | 4 | 0 | 2026-12-23 |
| rocker-x64-openblas | 4.6.2 | x86_64-pc-linux-gnu | openblas-pthread/libblas.so.3 | 4 | 0 | 2026-12-23 |
| rocker-x64-reference | 4.6.2 | x86_64-pc-linux-gnu | blas/libblas.so.3.12.1 | 4 | 0 | 2026-12-23 |
| windows-x64 | 4.6.2 | x86_64-w64-mingw32 | NA | 4 | 0 | 2026-12-23 |

**How far a result carries over.** 190 tasks ran on two or more of these platforms (pipeline benchmarks not counted). The method that was fastest overall was the fastest on every platform where it ran in 55% of the tasks, and within 1.5x of the fastest on every platform where it ran in 88%. The exceptions, each on its worst platform (without those that differ only in the number of threads):

| file | task | fastest overall | platform | slower than the best there | best there |
|:---|:---|:---|:---|:---|:---|
| `models/linear.csv` | dense, 2,000 rows x 800 columns | Rfast::lmfit() | macos-arm64 | 15x | RcppEigen::fastLmPure(method = 2) |
| `storage/storage.csv` | c_listcol_read | rws_compact | rocker-x64-openblas | 11x | rws_none |
| `storage/storage.csv` | c_listdf_read | rws_none | linux-x64 | 8.5x | rws_compact |
| `fastfns/b3_sortuniq.csv` | su_count_chr | kit_countOccur | macos-x64 | 4.4x | collapse_fcount |
| `models/linear.csv` | dense, 30,000 rows x 200 columns | RcppEigen::fastLmPure(method = 2) | rocker-x64-openblas | 3.4x | chol() of crossprod(X) |
| `storage/storage.csv` | a_numdf_write | qs2_t4_l1 | macos-x64 | 3.3x | rws_none |
| `storage/storage.csv` | f_shared10_write | rws | macos-x64 | 3.1x | rws_none |
| `vectorize/b7_join_cbind.csv` | combine 100 tables x 1000 keys | vec_cbind | windows-x64 | 2.5x | cbind_cols |
| `storage/storage.csv` | d_matrix_write | qs2_t4_l1 | macos-x64 | 2.4x | rws_none |
| `storage/storage.csv` | a_numdf_read | rws_none | linux-x64-devel | 2.3x | np_zstd † |
| `storage/storage.csv` | b_chartbl_threads_write | np_zstd † | linux-x64 | 2.2x | qs2_t4 |
| `vectorize/b1_rbind.csv` | rbind 5 dfs x 1e+06 rows | collapse_rbind | linux-arm64 | 2.2x | collapse_rowbind |
| `vectorize/b2_groups.csv` | group mean, 1e+06 rows, 100000 groups | collapse_fmean_GRP | macos-arm64-accelerate | 2.0x | collapse_fmean_3threads |
| `storage/storage.csv` | a_numdf_threads_write | qd_t4 | rocker-x64-openblas | 2.0x | qs2_t4 |
| `remote/ordering.csv` | a2c_join_agg | dt_good | macos-arm64-accelerate | 1.9x | duckplyr_good |
| `storage/storage.csv` | b_chartbl_read | rws_none | linux-arm64 | 1.8x | qd_t4 |
| `vectorize/b7_join_cbind.csv` | combine 100 tables x 10000 keys | cbind_cols | macos-arm64 | 1.8x | vec_cbind |
| `remote/ordering.csv` | a1_mutate_filter | dt_good | macos-x64 | 1.7x | duckplyr_bad |
| `models/linear.csv` | dense, 1,000,000 rows x 10 columns | RcppEigen::fastLmPure(method = 2) | linux-x64-devel | 1.7x | chol() of crossprod(X) |
| `vectorize/b1_rbind.csv` | rbind 1000 dfs x 10 rows | collapse_rbind | macos-x64 | 1.6x | collapse_rowbind_1thread |
| `fastfns/b2_matrix.csv` | matrix_rowSums | Rfast † | macos-arm64-accelerate | 1.5x | base |
| `fastfns/b3_sortuniq.csv` | su_sort_dbl | Rfast_Sort | linux-x64 | 1.5x | collapse_idx |

Codes in the storage rows: `a_numdf` numeric table, `b_chartbl` text table, `c_list*` 100,000 small tables, `d_matrix` matrix, `f_shared10` ten elements holding one table; `qs2_t4_l1` qs2 with 4 threads at level 1, `rws_*` the compression modes of rws, `qd` the qdata format, `np` nanoparquet (`np_zstd` at its default level, which does not compress). `dt_good` and `duckplyr_good`: data.table and duckplyr with the steps in the fast order.

A big advantage carries over, a small one often does not. Of the pairs of methods with a median advantage of 3x or more, 97% had the same order on every platform; from 2x to 3x 86%, from 1.5x to 2x 75%, below 1.2x 14%. For an advantage below 2x, or a task in this table, time it on the user's machine. A † marks a method whose output was not identical to that of the reference method on some platform.

## How to rerun

In the source repository, from `bench/`, on any OS, one script at a time under a memory cap (the runner skips scripts the machine can't meet):

``` sh
Rscript run_suite.R topics=storage   # or: Rscript run_capped.R <topic>/<script>.R [cap_gb]
```

Optional Linux container runs with CPU and memory limits: `bench/docker/`. Afterwards run `Rscript bench/refresh_outputs.R` from the repository root (tested versions, format throughput, these references). `.agents/skills/targets-performance-update/SKILL.md` there lists the full procedure.
