# Architecture

Three kinds of measurement feed the skill and the two websites. Each has its own way from the machine to a table:

```
benchmarks.yml       -> artifacts -> branch bench-results -> bench/site/, references/
bench-cloud.yml      -> logs -> bench/logs/save_runs.sh    -> bench/logs/raw/         -> bench/logs/collect.R           -> bench/<topic>/results/ -> site/
bench-runners-*.yml,
bench-stores.yml     -> logs -> bench/logs/save_runs.sh -r -> bench/logs/raw/runners/ -> bench/runners/probe_results.R  -> bench/{runners,stores}/results/ -> bench/runners/findings.md
```

## Benchmarks of pipelines, the skill and its website

| Path | Made by | From |
|---|---|---|
| `bench/<topic>/results/*.csv` | `bench/<topic>/*.R` via `bench/run_suite.R` or `run_capped.R` | synthetic data, package versions in rows |
| `bench/*/results/*_linux.csv` | `bench/docker/*.R`, `*.sh` via `bench/docker/run.sh`; `c5_mori_linux.csv` by `bench/targets_mech/c5_mori.R` with `C5_OUT` set | Linux container (`bench/docker/Dockerfile`) |
| `bench/docker/results/b7_duckdb_spill.csv` | transcribed by hand from the `bench/docker/b7_mem_duckdb.R` run log | Linux container, `--memory=2g` |
| `skills/targets-performance/references/<name>.md` | `quarto render references` (`references/<name>.qmd`, `_helpers.R`); `benchmarks.md` also with `bench/platform_results.R`; `benchmarks-full.md` holds every local row of the pipeline topics (`pipeline_files()` in `_helpers.R`), for searching | `bench/*/results/*.csv`, `data/sources/values_*.csv`, `facts_*.csv`, `skills/targets-performance/tested-versions.csv`, `format-throughput.csv`, `bench/ci-results/`, `bench/site/files.csv` (which files compare platforms, not methods) |
| `data/sources/facts_*.csv`, `values_*.csv` | research agents; `facts_G.csv` holds the facts first cited by the site guides and the references of 2026-12-22; `values_case.csv` transcribed from unpublished case notes | web sources, local help pages, unpublished case notes |
| `skills/targets-performance/tested-versions.csv` | `bench/write_tested_versions.R` | installed bench library |
| `skills/targets-performance/format-throughput.csv` | `bench/storage/write_throughput.R` | `bench/storage/results/storage.csv` |
| all three generated outputs above | `bench/refresh_outputs.R` (one command) | as above |
| `bench/ci/run_log.csv`, `bench/ci/logs/*.log` (gitignored) | `bench/run_suite.R` | scripts listed in `bench/suite.csv` |
| `bench-results` branch: `runs/<date>-<HHMMSS>-<sha7>/<label>/`, `latest/<label>/` (replaced per topic directory, so it can mix runs when a shard failed before uploading), `latest/versions.csv`, `index.csv` | `.github/workflows/benchmarks.yml` (`store` job) | per-runner artifacts `bench-<label>-s<shard>` (merged per label; run logs concatenated; `session_info.txt`, `machine_profile.txt`, `versions.csv` kept from the last shard copied, where optional packages of other shards can be old copies from the cached library: their true versions are in the `packages` column of the results): `bench/*/results/`, `bench/ci/` (run log, `session_info.txt`, `machine_profile.txt`, `versions.csv`); `latest/versions.csv` from the `check-updates` job's `versions` artifact, stored only when a runner wrote a run log |
| NEWS report `news-since-<date>.md` (bench scratch dir, not in repo) | `bench/news_since.R` | `skills/targets-performance/tested-versions.csv`; r-source `doc/NEWS.Rd`, CRAN GitHub mirror `NEWS.md`, `gh release list` |
| `bench/ci-results/<label>/`, `bench/ci-results/flags.csv` | `bench/ci_results.R` | `bench-results` branch (`latest/`, previous run via `index.csv`) |
| `bench/blas/results/blas.csv`, `blas_diffs.csv` (`blas_<variant>.rds` gitignored) | `bench/blas/blas.R`, once per BLAS variant | R's linked BLAS |
| `gh-pages` branch (results site); `bench/site/_site/`, `bench/site/figures/` locally (gitignored) | `quarto render bench/site` (`index.qmd` overview, one page per topic from `_topic.qmd`, `status.qmd`, `_data.R`, which reads through `bench/platform_results.R`; topic and results-file descriptions in `topics.csv` and `files.csv`; a new topic directory needs a `topics.csv` row, a stub page and a navbar entry in `_quarto.yml`); `site` job in `.github/workflows/benchmarks.yml` pushes it; served by GitHub Pages under the name of the repository | `bench-results` branch checkout (`BENCH_RESULTS`), `flags.csv` from `bench/ci_results.R` (`CI_FLAGS`) |
| guides on the site (`bench/site/guide-*.qmd`; order and descriptions in `guides.csv`; replacement tables from `swaps.csv`) | `quarto render bench/site` (locally `bench/render_site.R`, which reads the last fetched copy of the branch: run `git fetch origin` first), helpers in `_guide.R` | the same checkout; where it has no rows yet, the committed `bench/<topic>/results/*.csv`, labelled as one machine; citations from `data/sources/facts_*.csv` |
| optional packages in the benchmark library | `bench/install_extra.R` | `bench/extra_packages.csv` (written by hand; also read by `write_tested_versions.R out=` and `tests/test_run_suite.R`) |
| `bench/blind_test/results.csv` | by hand after each blind test | the agent's answer to `prompt.md`, scored against `problems.csv` |
| blind-test project (a temporary folder) | `bench/blind_test/make_project.R` | `bench/blind_test/project/`, synthetic data |

## Cloud machines

| Path | Made by | From |
|---|---|---|
| `bench/logs/raw/<run>.txt` | `bench/logs/save_runs.sh <run>` | logs of `bench-cloud.yml`; the runs up to 2026-12-25 are from `noamross/rcloud` |
| `bench/packages/results/packages.csv`, `examples.csv.gz` | `bench/packages/collect.R <folder>` | artifacts `runs-*` of the group `matrix`, in one folder per run |
| `bench/install/results/coverage.csv`, `availability.csv` | `bench/install/coverage.R <folder>` | package indexes, downloaded by `bench/install/fetch_indexes.sh` |
| `bench/containers/results/image_sizes.csv` | `bench/containers/image_sizes.sh` | image registries |
| `bench/install/results/on_the_fly.csv` | `bench/install/on_the_fly.sh` | first runs in local containers; the website does not use them |
| all other tables in the results of `install`, `environments`, `packages`, `containers`, `wasm` and `logs` | `bench/logs/collect.R` | `bench/logs/raw/`, `bench/install/sets/` |
| `bench/packages/packages.csv`, `bench/install/sets/matrix.txt` | `bench/packages/select.R` | CRAN downloads, and the topics listed in the script |
| `rproj.lock` in `bench/install/sets/*/`, `site/`, `templates/pipeline/` | `rig proj lock` | `rproj.toml` beside it |
| `bench/install/sets/*/renv.lock` | renv, once, for the comparison of tools | the package list `bench/install/sets/<set>.txt` |
| `bench/install/script_example/answer.R.lock` | `rig proj lock --script answer.R` | the header of `answer.R` |
| `check/wasm/package-lock.json` | `npm install` in `check/wasm` | `package.json` beside it |
| `bench/install/pixi_*/pixi.lock` | `pixi lock` | `pixi.toml` beside it |
| `check/domains-*.txt` | by hand | the agents' published allowlists |
| `site/*.csv` | by hand | judgment and explanations that the pages show beside the numbers |
| `site/_site/` (ignored by git) | `quarto render site` | `site/*.qmd`, `site/_data.R`, the results above, `data/sources/*_cloud.csv`, files of `templates/pipeline/` and `check/` |

## Several runners, and keeping results

| Path | Made by | From |
|---|---|---|
| `bench/logs/raw/runners/<run>.txt` | `bench/logs/save_runs.sh -r <run>` | logs of `bench-runners-*.yml` and `bench-stores.yml`; so far all from `noamross/rcloud` |
| `pipeline_runs.csv`, `pipeline_jobs.csv`, `pipeline_tasks.csv` in `bench/runners/results/` | `bench/runners/summarise_run.sh <run>...` | logs and job times, read from GitHub, of runs of `bench-runners-pipeline.yml` and the worker runs that they started |
| `cpu.csv`, `network.csv`, `silence.csv`, `launch.csv` in `bench/runners/results/`; `store.csv`, `keep.csv` in `bench/stores/results/` | `bench/runners/probe_results.R` | `bench/logs/raw/runners/`; the run ids are in the script |
| `bench/runners/results/runner_placement.csv` | `bench/runners/placement.sh` | the head of every job log of a repository |
| `bench/runners/results/local_checks.csv`, `bench/stores/results/store_checks.csv` | `local_checks.R`, `store_checks.R` beside them | checks on one computer |
| `bench/runners/results/idle_model.csv` | `bench/runners/idle_model.R` | a model, with start-up times from `pipeline_*.csv` |
| `bench/runners/findings.md`, `figures/` | `quarto render findings.qmd` in `bench/runners/` | `report_data.R`, the tables above, `data/sources/*_runners.csv` and `*_cloud.csv` |

Known gaps in these data:

- `network.csv`, run 51853605838: the worker of pair d started after the main job had stopped waiting, so nothing connected there. In pairs a and g, tailcat's worker had reached the probe's own time limit when its turn came, because iroh had stalled before it. These say nothing about the tunnels.
- `pipeline_*.csv`: runs whose tunnel never opened (51854191834) or whose store upload failed (51851331480) are left out.

## Sources from the web

`data/sources/facts_*.csv` hold claims, `values_*.csv` numbers, each with its page, a quotation and the date. `A` to `G` and `case` belong to the benchmarks of pipelines, `cloud` to cloud machines, `runners` to several runners and stores (checked with `bench/runners/check_sources.R`). A key that a page uses occurs only once in the files that the page reads; it stops otherwise.

## Workflows

Nothing starts on a push. The two tests start on pull requests that change what they test.

| Workflow | Starts | What |
|---|---|---|
| `benchmarks.yml` | monthly, or by hand | benchmarks of pipelines if versions changed, then the website from `bench/site/` |
| `bench-cloud.yml` | by hand | measurements of cloud machines, by group |
| `bench-runners-pipeline.yml` | by hand | one pipeline on several runners; starts `bench-runners-worker.yml` for each extra runner |
| `bench-runners-probe.yml` | by hand | processors, tunnels, start-up |
| `bench-stores.yml` | by hand | ways to keep results between runs |
| `r-env-check.yml` | called by other repositories | tries a repository in the environments of `check/environments.json` |
| `r-check.yml` | called by other repositories | checks an R package: Linux on a push, five systems on a pull request that is ready |
| `test-actions.yml` | pull requests, or by hand | the actions, `r-check.yml` and the templates on Linux, macOS and Windows |
| `test-check.yml` | pull requests, or by hand | `check/test.sh` on x86-64 |

## The actions

| Action | How it works |
|---|---|
| `actions/setup-r` | [rig](https://github.com/r-lib/rig) installs R and the packages, from the first of `rproj.lock`, `renv.lock` and `DESCRIPTION` that exists, or from `DESCRIPTION` if `r-version` is set. Later steps find `Rscript` on the `PATH` and the packages through `R_LIBS_USER`. R-devel on Linux gets binaries from `cran.r-universe.dev`, and the system libraries that these miss from Ubuntu |
| `actions/targets-store` | `restore` takes the newest entry of the Actions cache whose name begins like the store's, and fails if there is one that it cannot download. The input `also` names files outside the store that are kept with it. `save` looks in `meta/progress` whether the pipeline did anything, stores the folder under a new name, and looks whether it arrived. `save/summary.sh` writes what was built, what failed and what took longest to the page of the run |
| `actions/check-package` | `R CMD build` and `R CMD check`. `check.sh` reads the result and decides, `test.sh` tests that in eight ways with five variants of `templates/package` |

## The environment check

`check/check.sh <environment> <repo> <setup> <run>` prints one JSON line. An environment is one of three kinds:

- **This runner:** GitHub's own machines.
- **A container** with the platform's CPU, memory and disk. For agents, its only way out is a proxy (`check/allow.py`) that refuses hosts outside their allowlist. The repository's session hooks replace the setup command. Platforms that run images build the repository's `Dockerfile`, if it has one.
- **WebAssembly:** `check/wasm/run.sh` runs one R script in Node, Deno, a Cloudflare Worker or Supabase's runtime, without a shell.

`check/test.sh` tests the check itself: it must fail when something in a repository fails, and only then.
