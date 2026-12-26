# AGENTS.md: r-cloud-pipelines

R {targets} pipelines that run fast, on your own computer and on machines that start empty and disappear: agent skills, templates, reusable workflows, and the research and benchmarks behind them. Platform-neutral: skills, templates and the benchmark suite must not assume an OS, CPU, core count, R installer or container runtime unless they are about one.

The plugin ships one skill so far, `targets-performance`. Six more and one website follow, see `docs/merge-plan.md`. The packages `tarchive` and `crew.gha` have repositories of their own.

## Read first, by task

| Task | Read |
|---|---|
| Continue the work: where it stands, what comes next, traps | `docs/status.md` |
| The plan: packages, skills, actions, website | `docs/merge-plan.md` |
| Any change | `docs/decisions.md` |
| Where a file comes from | `docs/architecture.md` |
| Change the skill | `skills/targets-performance/SKILL.md`; edit references in `references/*.qmd`, never the rendered `.md` |
| Refresh benchmarks and references | `.agents/skills/targets-performance-update/SKILL.md` |
| Rerun or add a benchmark of pipelines | `bench/<topic>/`, `bench/suite.csv`, `.github/workflows/benchmarks.yml` |
| Measurements of cloud machines, several runners, stores | `.github/workflows/bench-*.yml`, `bench/logs/` |
| What was found about several runners, keeping results and tunnels | `bench/runners/findings.md` |
| Try a repository in imitated cloud environments | header of `check/check.sh` |
| Change an action or a template | the comments at its top, and its test in `.github/workflows/test-actions.yml` |
| The websites | `bench/site/`, `site/`: leave their content alone until step 6 of the plan |
| Check a claim's source | `data/sources/` |

## Layout

| Path | What |
|---|---|
| `skills/` | what the plugin ships. `skills/targets-performance/`: `SKILL.md`, `references/` (generated), `scripts/` (read-only) |
| `.claude-plugin/` | plugin and marketplace; raise both versions with every change to a skill |
| `.agents/skills/` | skill for the maintainer, not shipped; `.claude/skills` links to it |
| `.agents/shared/scripts/` | helpers for work on the packages `tarchive` and `crew.gha`, in folders beside this one; usage at the top of each |
| `references/` | Quarto sources of the skill's reference pages |
| `templates/` | folders to copy: `pipeline`, `package`, `app` (API or Shiny in a container), `webr-function` |
| `actions/` | actions for other repositories: `setup-r`, `targets-store/restore` and `save`, `check-package`. `.github/workflows/r-check.yml` is built from them |
| `check/` | imitated cloud environments; `check/wasm/` runs R in JavaScript runtimes |
| `bench/<topic>/` | scripts of one topic, with their results in `results/` |
| `bench/site/`, `site/` | the published website of the pipeline benchmarks, and the unpublished one about cloud machines |
| `data/sources/` | facts and values from the web, with their URLs |
| `docs/` | decisions, architecture, plan, status |
| `notes/` (ignored by git) | the maintainer's private notes |

Topics in `bench/`:

| Topics | What | Run by |
|---|---|---|
| `fastfns`, `vectorize`, `storage`, `targets_mech`, `remote`, `blas`, `models`, `textfiles`, `repeatable`, `startup` | speed of R code and pipelines | `bench/run_suite.R` from `bench/suite.csv`, here and in `benchmarks.yml` |
| `install`, `environments`, `packages`, `containers`, `wasm` | R on machines that start empty | `bench-cloud.yml` |
| `runners`, `stores` | one pipeline on several GitHub runners; keeping results between runs | `bench-runners-*.yml`, `bench-stores.yml` |
| `logs` | saved lines of the logs of `bench-*.yml`, and the script that makes tables of them | `save_runs.sh`, `collect.R` |

Shared scripts in `bench/`: `run_suite.R` and `run_capped.R` (memory caps; they stop only processes that the benchmark started), `ci_results.R` (import from branch `bench-results`), `ci_vs_local.R` (where the local winner loses on CI), `platform_results.R` (how far platforms agree), `news_since.R`, `unused_facts.R`, `refresh_outputs.R`, `render_site.R`, `deps.R`, `install_extra.R`. `bench/tests/` tests them, the shipped scripts and all code examples. `bench/blind_test/` is a pipeline with planted problems for trying the skill on a fresh agent. `bench/docker/` holds optional Linux container runs.

## How to run

```sh
cd bench && Rscript tests/run_all.R              # all R tests, about two minutes; run_all.R '<pattern>' runs some. Do not run
                                                 # test_ci.R and test_runner.R at once: the runner refuses to start twice
Rscript bench/refresh_outputs.R                  # from the repo root: versions, throughput, reference pages, checks;
                                                 # keep_versions=TRUE when no benchmark was rerun
cd bench && Rscript run_suite.R topics=storage   # or: Rscript run_capped.R <topic>/<script>.R [cap_gb]
bash check/test.sh                               # after a change to check/ (needs Docker, jq, perl, npm and Node)
bash actions/check-package/test.sh               # after a change to that action
bash actions/targets-store/test/summary.sh       # after a change to the summary on the page of a run
bash templates/app/test.sh                       # builds and calls the container (needs Docker)
cd templates/webr-function && npm ci && npm test # a function as WebAssembly, in Node and wrangler dev
bash check/check.sh claude-r templates/pipeline "bash setup.sh" "rig run make"   # tests the last commit

# after a change to the shell scripts in bench/runners/ (needs Docker):
docker build -t runners-test - < bench/tests/runners.Dockerfile
docker run --rm -v "$PWD:/repo:ro" runners-test bash /repo/bench/tests/test_host.sh   # and test_sbatch_count.sh
docker run --rm -v "$PWD:/repo:ro" ubuntu:24.04 bash /repo/bench/tests/test_sbatch.sh

# the packages, from the root of this repository
bash .agents/shared/scripts/package-tests.sh ../crew.gha                # installs it and runs all test files at once
bash .agents/shared/scripts/package-linux-check.sh ../crew.gha          # R CMD check --as-cran in a container (needs Docker)
bash .agents/shared/scripts/package-break.sh ../crew.gha inst/helper.sh helper 's/\$GITHUB_SHA/x/'   # do the tests notice?

# results of cloud runs: start a group, save the lines of its log, make the tables
gh workflow run bench-cloud.yml --ref <branch> -f group=<group>
bash bench/logs/save_runs.sh <run id> && Rscript bench/logs/collect.R
bash bench/logs/save_runs.sh -r <run id>         # runs of bench-runners-*.yml and bench-stores.yml, then:
cd bench/runners && Rscript probe_results.R      # tables of the probes
cd bench/runners && quarto render findings.qmd   # findings.md and figures/

Rscript bench/render_site.R                      # published site, from the fetched bench-results branch
quarto render site                               # the site about cloud machines
```

## Conventions

- Pages and documents take every number from results CSVs or `data/sources/`. Never type one. In `references/`: `pick()`, `ci_range()`, `val()`, `fn()`, and `ffn()` for claims. A sentence that compares ("beat", "about equal") has a `stopifnot()` in the first chunk or a computed value in it.
- Platform-neutral code: plain `Rscript` (rig optional), `processx`/`ps` rather than shell tools, `.Platform$path.sep`, core counts from `bench_cores()` and memory from `mem_budget_mb()`. Scripts skip what the machine can't run, and log it.
- Benchmarks: ratios over absolutes; check `identical()` on every rewrite; record machine, cores, R and package versions, date. One at a time, always under a memory cap. Keep any single object ≤ 400 MB. Scratch stores and big files go in `BENCH_SCRATCH` (default: a temp dir), never the repo.
- Reference pages render with the default R on PATH; `references/_helpers.R` uses base R only.
- Never `tar_make()` in a real project. Remote benchmarks: public no-key endpoints only; no writes anywhere.
- After editing a workflow: `actionlint`. `benchmarks.yml` runs monthly and publishes the website. Two start on pull requests, if these change what they test: `test-actions.yml` (`actions/`, `templates/`, `check/wasm/*.mjs`) and `test-check.yml` (`check/`). All others start by hand.
- `templates/webr-function/webr/` holds copies of files in `check/wasm/`. Change both. A test compares them.
- Actions and `setup.sh` files download fixed versions and compare checksums. A new version needs new ones, from the release page.
- Do not run two workflows that save many cache entries at once: they share a quota of uploads per minute. The account runs at most 20 jobs at once.
- Any change to the text of the store functions in `bench/stores/` makes every target that uses them out of date.
- A pull request stays a draft while work on it goes on. As soon as it can be merged (reviewed, checks pass, final text), change it to ready for review.
- Before every commit, run `Rscript bench/refresh_outputs.R` and `tests/run_all.R`; the first searches `skills/` for the patterns in `.private-names` (ignored by git), if present.

## Standing approvals

- 2026-11-03: local commits in this repo.
- 2026-11-03: create a public repo under github.com/noamross for this project, push to it, and dispatch the `benchmarks` workflow to test CI.
- 2026-11-02: install zap, Rfast2, fastverse, kit, fst in the benchmark library.
- 2026-12-22: push feature branches; dispatch `benchmarks`, whose `site` job publishes the results site; repair and rerun failed jobs. The merge of `public-resource` into `main` was approved twice, for that branch only: 0.6.0 (merged 2026-12-22), then 0.6.1 with the repairs after its CI run ("When current issues are fixed, merge, push, rebuild site"). Ask before the next merge or push to `main`.
- 2026-12-25: here, in `tarchive` and in `crew.gha`: commit, push feature branches, open pull requests, run Actions. Once each: the first push to `main` of `tarchive` and `crew.gha`, and the new name of this repository on GitHub (done). After the import, `rcloud` becomes private. Merges, releases, deletions and later pushes to `main`: ask.
- 2026-12-25: install R packages as needed for the merge, `tarchive` and `crew.gha`.
- 2026-12-25: one pre-release `store-test` in `tarchive`, made for a test and deleted afterwards. After the merge, rename the maintainer's local folder to `r-cloud-pipelines`.

## Package notes

- zap (coolbutuseless/zap 0d4101d, 0.1.1.9002) fails to build on R 4.6.2 (`Rf_findVar` removed from the R API). A local patched build can go in `bench/.extralib/` (gitignored), which `_common.R` adds to the library path. Storage scripts skip zap and fst when they are missing or fail to load.
- Packages of the pipeline benchmarks are in `bench/rproj.toml` (`Rscript deps.R` from `bench/` lists missing ones). Optional ones (experimental, large, or used by a few methods) are in `bench/extra_packages.csv`: `Rscript install_extra.R lib=.extralib` installs them outside the project library, and CI does it in a step that may fail. Methods of a missing package are skipped. rws is benchmarked at its development version (GitHub only), mizu at its CRAN release since 2026-12-22.
- `site/`, `templates/pipeline/`, `bench/runners/` and `bench/install/sets/*` are rig projects of their own. `findings.qmd` and the tests of the stores use packages of the user's library that are not in `bench/runners/rproj.toml`: that lock file holds only what the runners need.

## Don't

- Don't commit anything that names the maintainer's other projects, or code copied from them. Private material stays in `notes/` (gitignored).
- Don't commit files over 50 MB (GitHub rejects > 100 MB); keep large outputs gitignored and commit a summary CSV.
