# Changing code often: rebuild quickly, rerun less, keep old results


**When this matters.** The pipeline is edited and rebuilt many times a day, or it lives in several versions (git branches, worktrees), and each change reruns more targets, or takes longer, than it should. Ask the user two questions: how often do you rebuild after a small edit, and do you switch branches or use worktrees?

## Rebuild quickly after a small edit

One quick target is out of date, 942 are not:

| call                                                     | wall   |
|:---------------------------------------------------------|:-------|
| `tar_make() with a crew controller`                      | 1.9 s  |
| `tar_make(use_crew = FALSE)`                             | 962 ms |
| `tar_make(my_target, use_crew = FALSE, shortcut = TRUE)` | 905 ms |
| `tar_make(use_crew = FALSE, callr_function = NULL)`      | 312 ms |

Source: benchmark results `targets_mech/c13_edit_loop.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-22; not run on the CI platforms). Median of 5 edits.

- **`use_crew = FALSE`** ignores the controller for this one run. Starting workers costs more than a few quick targets take.

- **Name the target you work on**: `tar_make(my_target, use_crew = FALSE)`. `shortcut = TRUE` also skips the check of everything upstream of it and takes for granted that it is up to date[^1]: an edit further up goes unnoticed.

- **`callr_function = NULL`** skips the fresh R session. Objects of the current session can leak into the result, so use it only to look at something, never for results to keep[^2].

- **A small-data project** builds the whole graph on a sample. Give it a store of its own and choose it with an environment variable:

  ``` yaml
  # _targets.yaml
  main:
    store: _targets
  small:
    inherits: main
    store: _targets_small
  ```

  ``` r
  # _targets.R; run with TAR_PROJECT=small Rscript -e 'targets::tar_make()'
  n_max <- if (Sys.getenv("TAR_PROJECT") == "small") 1e4 else Inf
  ```

- **A few branches first**: `pattern = head(map(file), n = 3)`. After you remove `head()`, only the other branches run.

Fixed costs of every run (`.Rprofile`, packages, the check of the store) are in `diagnose.md` and `environment.md`.

## Rerun less

`tar_blast.R` lists, for each project function and global object, how many targets an edit can rerun and how long their commands took last time. Look at functions that are edited often and stand high in that list.

{targets} compares values, not only code: a target that reruns and returns the same value stops the spread (1 of 4 targets ran after such an edit). Comments and layout do not count as an edit.

- **No unused inputs.** Every target and function that a command names is a dependency, also one that is only passed on. Leave out the argument.
- **No functions in lists or R6 classes that many targets use.** {targets} compares a function by its code. A list or a class that holds functions counts as changed after every edit of its file: an added comment reran 3 of 3 targets, against 0 of 3 with plain functions. Define each function on its own, or give the list a file that seldom changes.
- **Keep what changes often out of what is expensive.** Labels, themes, messages and table formats belong in a function that only a late, quick target calls, not in a helper that the model target also reaches.
- **Rules in small tables.** Thresholds, code lists and mappings in a table target (or a CSV as a `format = "file"` target) rerun only what reads that table. The same values inside a widely used function rerun everything that calls it.
- **The same value on every run.** Time stamps inside a value, rows without a fixed order, sums over several threads (`query-order.md`) and random numbers that depend on the number of workers (`parallelism.md`) make a value new each time.
- **A small target that picks columns**, when the readers are slow and other columns change often. A change in a column that no step uses:

| setup                               | targets that ran | wall   |
|:------------------------------------|:-----------------|:-------|
| 3 steps take the whole table        | 4 of 4           | 425 ms |
| a small step picks the column first | 2 of 5           | 426 ms |

Source: benchmark results `targets_mech/c14_versions.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-22; not run on the CI platforms). When the readers are quick, let them read their columns from one parquet file instead: all of them rerun, but the pipeline is simpler (`shared-inputs.md`).

## Several versions of the code

The default store keeps one version of each value. Going back to an earlier version of the code (undo, `git switch`) therefore reruns every step that differs, although its result was once there. A content-addressed store (CAS) names files by their content and keeps all versions. It only helps if the metadata file, which says which version belongs to which target, moves with the code[^3]:

``` r
# _targets.R
tar_option_set(repository = tar_repository_cas_local("/path/shared/by/all/checkouts/cas"))
# in the list of targets: raw input files, and fetches that must not run again, stay outside
tar_target(raw_csv, "data/raw.csv", format = "file", repository = "local")
```

``` sh
# .gitignore: track _targets/meta/meta, nothing else of the store
_targets/*
!_targets/meta
_targets/meta/*
!_targets/meta/meta
cas/
# .gitattributes: no conflict when two branches both rebuilt something
_targets/meta/meta merge=union
```

Four steps in a row; switching back to a version that differs in the second one:

| setup                           | targets that ran | wall   |
|:--------------------------------|:-----------------|:-------|
| default store                   | 3 of 4           | 2.1 s  |
| default store + metadata in git | 3 of 4           | 2.1 s  |
| CAS                             | 3 of 4           | 2.1 s  |
| CAS + metadata in git           | 0 of 4           | 506 ms |

A second checkout, such as a worktree:

| setup                        | targets that ran | wall   |
|:-----------------------------|:-----------------|:-------|
| empty store                  | 4 of 4           | 2.6 s  |
| copied store                 | 0 of 4           | 488 ms |
| shared CAS + metadata in git | 0 of 4           | 458 ms |

Source: benchmark results `targets_mech/c14_versions.csv` (Darwin arm64, 12 cores, R 4.6.1; run 2026-12-22; not run on the CI platforms).

- **Without CAS**, one store per worktree works too: copy `_targets/` into the new worktree (`cp -Rc` on macOS and `cp -r --reflink=auto` on Linux share the disk blocks where the file system can).
- After a merge conflict in the metadata file either side is safe to keep: {targets} checks each target again and reruns what does not match.
- **One parquet file with many readers** needs a name per version. With a fixed name each version overwrites the other; the CAS or a content hash in the name keeps both:

| setup                                | targets that ran | wall   |
|:-------------------------------------|:-----------------|:-------|
| local file, one fixed name           | 1 of 13          | 1.6 s  |
| file target in the CAS               | 0 of 13          | 462 ms |
| local file, content hash in its name | 0 of 13          | 417 ms |

``` r
write_big <- function(d, dir = "data") {
  dir.create(dir, showWarnings = FALSE)
  tmp <- tempfile(tmpdir = dir, fileext = ".parquet")
  nanoparquet::write_parquet(d, tmp)
  path <- file.path(dir, sprintf("big-%s.parquet", substr(tools::md5sum(tmp), 1, 12)))
  file.rename(tmp, path)
  path
}
tar_target(big_file, write_big(make_big()), format = "file", repository = "local")
```

Before you propose CAS, tell the user:

- {targets} still calls it experimental[^4].
- **Raw input files must stay out of it.** Give every `format = "file"` target that points to a raw file `repository = "local"` before the first build with CAS. Otherwise {targets} keeps its own copy and no longer looks at the file: an edit of the raw file goes unnoticed, and the next reader that runs puts the old version back over the edit. If such a target is later removed, pruning the metadata and collecting garbage deletes the only copy.
- **The switch reruns the whole pipeline once, slow or paid fetches included.** A new `repository` or `format` makes a target outdated, also behind `tar_cue_force()` with `command = FALSE, depend = FALSE`. Write the current values into the fetch targets first (`repository = "local"` and their `format`), then change the option.
- **Garbage collection looks at one checkout only.** `tar_repository_cas_local_gc()` deletes every object that the metadata of this checkout does not name[^5], also those that other branches and worktrees still need; they then rebuild. The folder grows until you run it.
- Scripts that read the store need `TAR_ASK=false` (`storage-formats.md`).

## Fetches that code edits do not repeat

| Target | Rule |
|----|----|
| Computed values | the default cue |
| Slow, limited or paid fetch | `tar_cue_force()` as below: runs only on request |
| Fetch that should refresh by age | `tarchetypes::tar_age(name, command, age = as.difftime(7, units = "days"), cue = tar_cue(command = FALSE, depend = FALSE))`; without `cue =` it also runs after a code edit |
| Local file | `format = "file"` |
| Remote file with an ETag or Last-Modified header | `format = "url"` |
| Quick check whose value rarely changes | `tar_cue("always")`; its readers rerun only when the value is new |

``` r
tar_target(as_of, as.Date("2026-12-01")),
tar_target(raw, download_data(as_of),
  cue = tarchetypes::tar_cue_force(Sys.getenv("UPDATE") == "1", command = FALSE, depend = FALSE))
```

`UPDATE=1 Rscript -e 'targets::tar_make()'` fetches again. Editing `download_data()` does not. With `depend = FALSE` a new `as_of` date does not either: set `UPDATE=1` when you change the date.

## Long builds that survive an error

``` r
tar_option_set(error = Sys.getenv("TARGETS_ERROR", "stop"), workspace_on_error = TRUE)
```

- `TARGETS_ERROR=continue` for a build that runs overnight: everything that does not need the failed target is built, also the other branches of its pattern. `"trim"` does not start those other branches. Do not use `"null"`: it hands `NULL` to later targets, which can then finish with wrong values.
- Afterwards, `tar_meta(fields = error, complete_only = TRUE)` lists the errors, and `tar_workspace(<name>)` loads the inputs and the seed of a failed target.
- On CI, restore `_targets/` from a cache or a branch before `tar_make()`, or every run starts from nothing. `targets::tar_github_actions()` writes such a workflow.

## Traps

- `tar_make(names = )` leaves everything else out of date. Run a plain `tar_make()` before you trust a report.
- Renaming a target, a branch key or a function's argument reruns it. Do that together with a change that reruns it anyway.
- In CI and in a second checkout the time stamps of files differ. {targets} then compares hashes, which takes longer but reruns nothing[^6].

[^1]: Source: <https://docs.ropensci.org/targets/reference/tar_make.html> (retrieved 2026-12-22; it assumes all the dependencies are up to date, so please use with caution).

[^2]: Source: <https://docs.ropensci.org/targets/reference/tar_make.html> (retrieved 2026-12-22; However, callr_function should not be NULL for serious reproducible work.).

[^3]: Source: <https://docs.ropensci.org/targets/reference/tar_repository_cas_local.html> (retrieved 2026-12-22; If you commit the \_targets/meta/meta file to version control alongside the source code, then you can revert to a previous state of your pipeline with all your targets up to date).

[^4]: Source: <https://docs.ropensci.org/targets/reference/tar_repository_cas_local.html> (retrieved 2026-12-22; Local content-addressable storage (CAS) repository (an experimental feature)).

[^5]: Source: <https://docs.ropensci.org/targets/reference/tar_repository_cas_local_gc.html> (retrieved 2026-12-22; Deletes all the files in the local CAS which are not in tar_meta(targets_only = TRUE)\$data, including all locally saved historical data of the pipeline.).

[^6]: Source: <https://docs.ropensci.org/targets/reference/tar_option_set.html> (retrieved 2026-11-02; If it agrees with the timestamp recorded in the metadata, then targets considers the file unchanged.).
