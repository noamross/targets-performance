---
name: targets-performance-update
description: "Refresh the targets-performance skill and its results site from their source repository: pull the cross-platform CI benchmark results, scan R, package and system-library NEWS and the web for performance changes since the tested versions, test the shipped scripts against the installed packages, rerun on the current machine only what CI flags or cannot run, regenerate tested versions, format throughput, reference pages and site guides, re-verify the cited sources, try the skill on a pipeline with planted problems, bump the plugin and marketplace versions and validate. Works on any OS. Use when check_versions.R reports newer or older packages, after a major package release (targets, crew, qs2, duckdb, data.table, collapse), when CI flags changes, or when a reference looks stale. Keywords: targets-performance, benchmarks, CI, GitHub Actions, bench-results, NEWS, rerun, tested-versions, format-throughput, blind test, quarto render, references, guides, sources, plugin version, claude plugin validate."
argument-hint: "[topics to rerun locally, e.g. 'storage targets_mech' or 'none'] [--dispatch-ci]"
---

# targets-performance-update

Refresh the skill's evidence and regenerate everything derived from it. One job: refresh. Changing advice is proposed to the user, not done silently.

## Environment

- Needs a local agent with a shell, R (any installer; `Rscript` on PATH), Quarto, git, and a clone of the skill's source repository. Optional: `gh` (CI dispatch, tool release lists), a container runtime (Linux runs with CPU/memory limits). Works on Linux, macOS and Windows; don't assume the machine's OS, cores or memory: read them from `machine_profile.R`.
- claude.ai cannot run this; it can only review results someone pastes.

## Before starting

1. Open the source repository and read `AGENTS.md` (conventions, standing approvals), `docs/architecture.md` (what makes each file) and the open questions in `docs/decisions.md`.
2. Ask the user which topics, if any, to rerun on this machine, whether to run the blind test (step 7; it costs the tokens of one long agent run), and whether it may install or upgrade packages. From `bench/`, `Rscript deps.R` and `Rscript install_extra.R dry=TRUE` list the missing required and optional packages (`bench/rproj.toml`, `bench/extra_packages.csv`); `deps.R install=TRUE` and `install_extra.R lib=.extralib` install them. Never upgrade in passing.
3. Run `Rscript skills/targets-performance/scripts/machine_profile.R` and keep the output with the date.
4. Run `cd bench && Rscript tests/run_all.R`. Start from tests that pass.

## 1. Pull CI results

The GitHub Actions workflow `benchmarks.yml` reruns the suite rows with `ci == TRUE` (`bench/suite.csv`) on a matrix of OSs, CPU architectures, BLAS libraries and R versions every month if R or package versions changed, and stores results on the `bench-results` branch. This is the main evidence; it doesn't depend on where you run.

```sh
cd bench
Rscript ci_results.R     # import, and flag what changed since the previous run
Rscript ci_vs_local.R    # where the local winner, which the references quote, loses on CI
```

- `ci_results.R` copies the latest run per runner into `bench/ci-results/<label>/` (`benchmarks.md` and the "CI" columns and ranges of the other references read it) and compares it with the full run before. It prints the scripts that failed and what more than half of the platforms agree on: methods that give no time any more, and changes of more than 25% of one method, of the fastest method or of a whole topic. Each line names the reference page it feeds. Look for their cause in the NEWS (step 2) and check what that page says about them. All other changes are in `bench/ci-results/flags.csv`. They are mostly chance, because the runners differ from run to run; read those whose `labels` have something in common, such as the operating system or the BLAS.
- A failed row of topic `tests` comes first: a shipped script or the memory cap does not work on that platform.
- A number from a task that `ci_vs_local.R` lists must not stand as general advice. Name the platforms it holds on, or recommend the method that is close to the best on all of them. In a reference, `ci_range()` prints the range of a ratio over the platforms for a table, `ci_span()` and `ci_count()` give it for a sentence, and `ci_ratio()` returns it per platform; `swap_tbl()` adds the range by itself.
- A check in a page that compares timings (`stopifnot()`) uses the median over the platforms and leaves room for noise: single times vary by a quarter or more from run to run, and a check that stops in a guide stops the publication of the whole site.

If the stored run is older than the latest package releases, ask the user before dispatching a fresh run (`gh workflow run benchmarks.yml -f force=true`; it takes hours, uses CI minutes, and publishes the results site at the end).

Starting and repairing runs:

- After a change to scripts or to the workflow, first run only the changed scripts on every platform: `gh workflow run benchmarks.yml --ref <branch> -f force=true -f scripts=<topic>/<script>.R`. The results go to `runs/`, not to `latest/`. It also shows whether the jobs that store results and publish the site still work. Then start the full run. R-devel runs only with `-f devel=true`; it compiles every package, which adds an hour or more.
- `gh run watch <id> --compact --exit-status` follows a run. A failed script stops neither the other jobs nor the storing of results; its log is in the artifact `bench-<label>-s<shard>` under `ci/logs/`.
- A repair needs a commit and a new run: `gh run rerun --failed` repeats the old commit.
- Stop a full run with `gh run cancel --force <id>`. Without `--force`, the job that stores results may still run and put unfinished results in the place of complete ones.
- "The hosted runner lost communication with the server" usually means that the machine ran out of memory. There is no log then: look at what that step runs in parallel.
- A test that passes on a normal machine can fail in a container, where stopped processes stay in the list as zombies, and on Windows, where R ends the processes that `system2()` started when it ends itself.

## 2. Check NEWS and recent developments

```sh
cd bench && Rscript news_since.R        # pkgs=targets,qs2  all=TRUE  r=FALSE  tools=FALSE
```

It reads `tested-versions.csv` and lists NEWS items newer than the tested versions for R (r-source `NEWS.Rd`, including R-devel and patched) and each tested package (`NEWS.md` from CRAN's GitHub mirror), flagging items that mention speed, memory, threads, caching, serialization and similar. With `gh` it also lists releases since the tested date for related system libraries (OpenBLAS, duckdb, Arrow, zstd, curl). The flags are broad: read every flagged item and keep those that change what a pipeline author should do. `tested-versions.csv` leaves out the optional packages (glmnet, fixest and others); a second run with `tested=ci-results/linux-x64/ci/versions.csv` covers them, against the versions that CI last used. It lists them from the first CI run after 2026-12-22 on.

Then search the web for developments since the tested date that NEWS files miss: new packages or tools for fast R, `{targets}`/`crew` performance features, duckdb and Arrow R features, BLAS and OpenMP changes on each OS, and posts on the Posit, tidyverse, R Consortium, duckdb, data.table and rOpenSci blogs. Prefer primary sources (NEWS, release notes, docs, the author's post). Look up the packages in `bench/extra_packages.csv` that come from GitHub: one that has reached CRAN gets a new `ref` there, and its warnings in the references change.

For each finding that matters:

- Record it in `data/sources/facts_<topic>.csv` (claims) or `values_<topic>.csv` (numbers) with the exact URL, retrieval date and a short verbatim quote.
- If a release fixes wrong results, raise the lowest version that the skill and the guides recommend, everywhere they name one, and give the reason.
- If it needs evidence, add or extend a benchmark script and its `bench/suite.csv` row (`ci` TRUE when it runs on GitHub runners; set `needs`, `min_cores`, `min_ram_gb`), so the next CI run measures it on every platform.
- Propose the advice change to the user.
- Close it: applied (a page cites it), rejected (reason in `docs/decisions.md`) or open (a row in its open questions). `Rscript unused_facts.R since=<date of the previous pass>` lists the recorded facts that no page uses.

## 3. Test the shipped scripts

After any upgrade, and after any change to a script:

```sh
cd bench && Rscript tests/test_scripts.R
```

It runs every script in `skills/targets-performance/scripts/` the way a user would, on a small pipeline with branches, a custom format and, in a second copy, a `_targets.yaml`. `known_broken` at the top of the test names the cases that do not work yet; when one starts to work, take it out. A new script or argument gets a case.

## 4. Rerun on this machine (only what's needed)

Rerun the topics the user chose, CI flags you want to confirm, and rows CI doesn't run (`ci == FALSE` in `suite.csv`). From `bench/`, one script at a time, each under a memory cap that also covers detached workers:

```sh
Rscript run_suite.R topics=storage              # or scripts=a.R,b.R; ci=TRUE for the CI set
Rscript run_capped.R <topic>/<script>.R [cap_gb]
```

- The runner skips rows the machine can't meet (`min_cores`, `min_ram_gb`, `needs`) and logs why. Results carry `machine` (set `BENCH_ENV_LABEL` to a descriptive label), `cores`, `r_version`, `run_date`.
- Several scripts replace rows with the same topic/task/n/method key, whatever the machine. Before rerunning on a machine other than the one that made the committed rows, move the topic's results aside or write to a copy, so local rows don't overwrite the reference rows the `.qmd` files pick.
- Switching BLAS or OpenMP builds changes the whole R installation: ask first, and restore afterwards.
- Optional Linux container runs: `bench/docker/` (Dockerfile; `run.sh <mem> <cpus> <shm> <cmd>`).

### Before trusting a number

Check these for every new or changed benchmark, and for an old one whose result surprises you:

- **The label is what ran.** A case named after an option sets that option on the targets that matter. For `retrieval`, `memory` and thread counts, look at which process reads, or at the value inside the worker, not only at the code.
- **The task name is right.** Check the formula against its definition, not only the methods against each other: all of them can compute the same wrong thing.
- **The work is done.** ALTREP columns, arrow and duckplyr tables, and lazy readers postpone it: time the read together with a use of the values.
- **Nothing is reused between repetitions.** Some objects store their factorization, and duckdb and the operating system cache files: build a fresh object, and say whether the file was cached.
- **Each case has its own R process** when memory is compared. Peaks and grown heaps carry over to the next case.
- **Memory counts each page once.** The sum over processes counts shared memory several times, and the drop in free memory is wrong while workers of the case before still exit. Use the proportional set size, which only Linux reports (`pss_mb()` in `bench/targets_mech/_tm.R`; elsewhere run the case in `bench/docker/`). A figure below the size of the data that the processes must hold is an error.
- **Threads were set before R started.** BLAS and OpenMP read their variables at start-up, so `Sys.setenv()` in the script is too late.
- **Rows are distinct.** A row with the same topic, task, n and method replaces the earlier one: anything else that varies goes into `task` or `method`.
- **Results were compared** with the slow method, with `identical()` or a stated tolerance, on data that has missing values, ties and small groups.
- **More than one size and shape.** A gain at one size is a gain at that size.
- **The clock is fine enough.** A call of a few milliseconds has to be repeated inside one timing.
- **The machine was idle.** The runner refuses to run beside another benchmark, but it does not see other work.

Rerun the timings behind a headline claim (anything `SKILL.md` or a guide states first) on another occasion. If the two runs differ by more than the claim allows, a third run shows which was the outlier; quote the smaller gain if it does not. A busy machine does not slow all methods alike, so it can change the ranking and not only the times.

## 5. Regenerate

```sh
# from the repo root, with an R library that has knitr and rmarkdown
Rscript bench/refresh_outputs.R    # keep_versions=TRUE when no benchmark was rerun with the installed library
Rscript bench/render_site.R        # the results site, from the fetched bench-results branch, into bench/site/_site/
```

`refresh_outputs.R` writes `tested-versions.csv` and `format-throughput.csv`, renders every reference (`quarto render references`), checks the source CSVs for malformed rows and greps `skills/` for patterns in the local `.private-names` file if present. A render error means that a result row changed name or count, or that a new result contradicts a sentence (`stopifnot()` in the page's first chunk): fix the `.qmd`, not the rendered `.md`. Give a new sentence that compares two results such a check.

Read the reference diffs (`git diff skills/targets-performance/references`) and the CI cross-platform table. Where a ratio crossed a decision threshold, or the fastest method differs by platform, propose the text change (state which platforms it holds on).

The site is for people who use R but not this skill. A finding that helps them goes into a guide as well:

- `bench/site/swaps.csv` holds replacements of one function by another; `bench/site/guide-*.qmd` hold strategies; `guides.csv` lists the guides. The numbers come from the results files through `_guide.R`, so read the rendered pages after new results: a sentence such as "twice as fast" must follow from a computed value or be reworded.
- Readers copy the code. Show the code that was timed, and run it on awkward input before you publish it: missing values, columns in another order, duplicated columns, few groups. For a statistical shortcut compare everything that a reader uses next, not only the coefficients: standard errors, AIC and BIC, predictions, the smoothness of a curve. Where the fast version differs from the usual one, the page says so.
- Swap tables, there and in the skill, hold only replacements that most pipelines could use. A special case (one model type, one file type) goes into the page about that subject.
- `tests/test_site.R` checks menus, topics and file descriptions, `tests/test_guides.R` runs the code examples; `tests/test_references.R` does the same for the references.

## 6. Re-verify sources

Spot-check `data/sources/facts_*.csv` and `values_*.csv` URLs (at least those whose package had a release since `retrieved`), update `retrieved` and the quote, and add an archive link for pages likely to change. Flag what you couldn't re-verify; don't delete without asking.

## 7. Blind test (ask first)

Worth its cost after a change to the skill's steps, scripts or decision tables. It shows what an agent finds with the skill, and where the skill misleads it.

1. `Rscript bench/blind_test/make_project.R` writes a pipeline with planted problems, builds it (about a minute) and prints the folder.
2. Fill in `bench/blind_test/prompt.md` and give it to a fresh agent. It must not see `bench/`, `docs/` or this conversation.
3. Score the answer against `bench/blind_test/problems.csv` and add rows to `results.csv`: found or not, and whether the idea came from the skill or from the agent's own knowledge. "Own knowledge" is a gap in the skill too: the next agent may not have it.
4. Check each complaint about the skill yourself before acting on it; the agent can be wrong. Confirmed ones become proposals to the user.

Never edit the skill to match the planted problems. Add a problem when a real pipeline shows one that the test lacks.

## 8. Release

1. Bump the version in `.claude-plugin/plugin.json` and `.claude-plugin/marketplace.json` (same number); run `claude plugin validate .` and `Rscript tests/run_all.R` (from `bench/`).
2. Record what changed (CI run used, topics rerun locally and on which machine, notable shifts, rejected findings) in `docs/decisions.md`.
3. Commit only with the user's approval or a standing approval in `AGENTS.md`; never push without asking.

## Subagents

| Step | Tier | Effort |
|---|---|---|
| Run one benchmark script and report exit status, peak memory and rows written | small, fast model | low |
| Triage flagged NEWS items (a few packages per subagent) | small, fast model | low |
| Spot-check source URLs and quotes | small, fast model | low |
| Web search for recent developments; decide which findings change advice | current model | default |
| Fix a `.qmd` after a result rename; read diffs and CI flags, propose advice changes | current model | default |
| Blind test: the agent under test, without session history | current model | default |
| Review of the finished pass, without session history | current model | default |

Run benchmark subagents one after another, never in parallel.

## Keeping this skill current

When the benchmark layout changes (new topic, renamed script, new results file), update these in the same change; the tests in brackets notice most omissions:

- `bench/suite.csv`, the topic shards and package list in `.github/workflows/benchmarks.yml`, `bench/extra_packages.csv` (`test_run_suite.R`)
- `bench/site/topics.csv` and `files.csv`, the topic's page and its menu entry (`test_site.R`)
- the topic map in `bench/ci_results.R`, `bench/refresh_outputs.R`, `docs/architecture.md` and this skill

Edit this skill in its source repository, not an installed copy.
