# AGENTS.md: targets-performance

Source for the `targets-performance` agent skill (speeding up R {targets} pipelines) and its `targets-performance-update` sub-skill, built from web research and benchmarks. Platform-neutral: the skill, the update procedure and the benchmark suite must not assume an OS, CPU, core count, R installer or container runtime. Cross-platform evidence comes from the CI matrix; local runs (a 12-core macOS arm64 machine, an arm64 Linux container) are kept as informational rows.

## Read first, by task

| Task | Read |
|---|---|
| Merge with `rcloud` into `r-cloud-pipelines`, build `tarchive` and `crew.gha` | `docs/merge-plan.md` |
| Change the skill | `skills/targets-performance/SKILL.md`, `docs/decisions.md`; edit references in `bench/report/*.qmd`, never the rendered `.md` |
| Refresh benchmarks and references | `skills/targets-performance-update/SKILL.md` |
| CI benchmarks (workflow, suite, importing results) | `.github/workflows/benchmarks.yml`, `bench/suite.csv`, `docs/architecture.md` |
| Rerun or add a benchmark | `bench/<topic>/`, `bench/suite.csv`, `docs/architecture.md` |
| Change the results site or its guides | `bench/site/` (`_guide.R`, `guides.csv`, `swaps.csv`), `docs/decisions.md` |
| Check a claim's source | `data/sources/facts_*.csv`, `values_*.csv` |

## Layout

- `skills/targets-performance/`: the skill (`SKILL.md`, `references/` generated, `scripts/`). `skills/targets-performance-update/`: sub-skill that refreshes it. Repo is a Claude Code plugin + marketplace (`.claude-plugin/`); bump both versions on every skill change and run `claude plugin validate .`.
- `bench/`: benchmark scripts per topic; results in `bench/<topic>/results/`. Packages: `bench/rproj.toml` (`Rscript deps.R` from `bench/` lists missing ones; rig users can `rig proj sync`).
- `bench/suite.csv` + `bench/run_suite.R`: script manifest (memory cap, `ci` flag, `needs`, `min_cores`, `min_ram_gb`) and the cross-platform capped runner. It counts and stops only the processes that the benchmark started, detached workers included. `bench/run_capped.R <script> [cap_gb]` runs one script.
- `.github/workflows/benchmarks.yml`: reruns the CI rows on an OS/arch/BLAS/R-version matrix when versions change; stores results on the `bench-results` branch. `bench/ci_results.R` imports them to `bench/ci-results/`. `bench/ci_vs_local.R`: where the local winner loses on CI. `bench/news_since.R`: NEWS since tested versions. `bench/unused_facts.R`: recorded facts that no page uses.
- `bench/tests/`: tests of the runner, the site, the code examples of the guides and of the references, and the scripts the skill ships (`run_all.R` runs all; two of them also run in CI as topic `tests`). `bench/blind_test/`: a pipeline with planted problems for trying the skill on a fresh agent.
- `bench/extra_packages.csv` + `bench/install_extra.R`: optional packages.
- `bench/site/`: Quarto website of CI results, for anyone who uses R: guides (`guide-*.qmd`) and one page per topic (plots), built by the `site` job and pushed to `gh-pages` (https://noamross.github.io/targets-performance/; Pages must be enabled on that branch). Local: `Rscript bench/render_site.R`.
- `bench/report/`: one Quarto source per reference (`<name>.qmd`, `_helpers.R`, `_quarto.yml`), rendered to gfm in `skills/targets-performance/references/`. Numbers come only from results CSVs (`pick()`; `ci_range()` for the range over the CI platforms) or `data/sources/values_*.csv` (`val()`, `fn()`); claims from `facts_*.csv` (`ffn()`). A sentence that compares ("beat", "about equal") has a `stopifnot()` in the page's first chunk or a computed value in it.
- `bench/platform_results.R`: reads the results of all platforms and computes how far they agree; used by the site and by `benchmarks.qmd`.
- `bench/docker/`: optional Linux container runs with CPU/memory limits.
- `bench/refresh_outputs.R`: regenerates tested-versions, format-throughput and references, then runs the CSV and private-name checks.
- `data/sources/`: per-topic facts and values CSVs with source URLs.
- `notes/` (gitignored): the maintainer's local notes and approval sheets.

## How to run

```sh
cd bench && Rscript run_suite.R topics=storage   # or: Rscript run_capped.R <topic>/<script>.R [cap_gb]
cd bench && Rscript tests/run_all.R              # all tests, about a minute
Rscript bench/refresh_outputs.R                  # from the repo root; needs Quarto and knitr + rmarkdown;
                                                 # keep_versions=TRUE when no benchmark was rerun
```

## Conventions

- Platform-neutral code: plain `Rscript` (rig optional), `processx`/`ps` rather than shell tools, `.Platform$path.sep`, core counts from `bench_cores()` and memory from `mem_budget_mb()`. Scripts skip what the machine can't run (logged) instead of failing.
- Benchmarks: ratios over absolutes; check `identical()` on every rewrite; record machine, cores, R and package versions, date in results. One benchmark at a time, always under a memory cap (`run_suite.R`/`run_capped.R`). Keep any single object ≤ 400 MB. Scratch stores and big files go in `BENCH_SCRATCH` (default: a temp dir), never the repo.
- References render with the default R on PATH; `_helpers.R` uses base R only.
- Never `tar_make()` in a real project. Remote benchmarks: public no-key endpoints only; no writes anywhere.
- Before every commit, run `Rscript bench/refresh_outputs.R` (see above) and `tests/run_all.R`; the first greps `skills/` for patterns in the local gitignored `.private-names` file (if present).

## Standing approvals

- 2026-11-03: local commits in this repo.
- 2026-11-03: create a public repo under github.com/noamross for this project, push to it, and dispatch the `benchmarks` workflow to test CI.
- 2026-11-02: install zap, Rfast2, fastverse, kit, fst in the benchmark library.
- 2026-12-22: push feature branches; dispatch `benchmarks`, whose `site` job publishes the results site; repair and rerun failed jobs. The merge of `public-resource` into `main` was approved twice, for that branch only: 0.6.0 (merged 2026-12-22), then 0.6.1 with the repairs after its CI run ("When current issues are fixed, merge, push, rebuild site"). Ask before the next merge or push to `main`.

- 2026-12-25: here (to be renamed `r-cloud-pipelines`), in `tarchive` and in `crew.gha`: commit, push feature branches, open pull requests, run Actions. Once each: the first push to `main` of `tarchive` and `crew.gha`, which are empty, and the new name of this repository on GitHub. After the import, `rcloud` becomes private. Merges, releases, deletions and later pushes to `main`: ask.
- 2026-12-25: install R packages as needed for the merge, `tarchive` and `crew.gha`.

## Package notes

- zap (coolbutuseless/zap 0d4101d, 0.1.1.9002) fails to build on R 4.6.2 (`Rf_findVar` removed from the R API). A local patched build can go in `bench/.extralib/` (gitignored), which `_common.R` adds to the library path. Storage scripts skip zap and fst when they are missing or fail to load.

- Optional packages (experimental, large, or used by a few methods) are listed in `bench/extra_packages.csv`, not in `bench/rproj.toml`. `Rscript install_extra.R lib=.extralib` (from `bench/`) installs them outside the project library; CI does it in a `continue-on-error` step. Methods of a missing package are skipped. rws is benchmarked at its development version (GitHub only), mizu at its CRAN release since 2026-12-22.

## Don't

- Don't commit anything that names the maintainer's other projects, or code copied from them. Private material stays in `notes/` (gitignored).
- Don't commit files over 50 MB (GitHub rejects > 100 MB); keep large outputs gitignored and commit a summary CSV.
