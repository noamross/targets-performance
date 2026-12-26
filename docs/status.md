# Status and handoff

As of 2026-12-25. Read this first, then [merge-plan.md](merge-plan.md) for the plan and [decisions.md](decisions.md) for the reasons.

## Where things stand

| Step of the plan | State |
|---|---|
| 1. Merge of `rcloud` | done, pull request 6. `rcloud` is private, the local folder is renamed |
| 2. Actions and templates | pull request 7, reviewed. It waits for the merge |
| 3. tarchive | the package is written, with its own `docs/`; see "For step 3" |
| 4. crew.gha | design in the plan, a prototype of the launcher ran on one computer; the repository is empty |
| 5. Skills | only `targets-performance` exists |
| 6. Website | not begun, see "Website" in the plan. The two old ones are unchanged |
| 7. Release | |

## What needs the maintainer

- **Now:** the merge of pull request 7, and marks for the decisions that are still `proposed`.
- **Once:** add the marketplace again, because its name has changed: `claude plugin marketplace remove targets-performance`, then the install line of the [README](../README.md).
- **For step 4:** a Tailscale account, and an OAuth client or a trust for GitHub's identity tokens that Actions can use. It must not be pasted into a chat.
- **At some point:** open `templates/pipeline/` in one real Claude session, one Copilot session on Actions and one in Copilot's sandbox; try the containers and Workers of `templates/app/` and `templates/webr-function/` on real accounts.
- **Later:** new benchmarks and repeated ones. Both are [open questions](decisions.md#open-questions).

## Left from step 2

- Whether `targets-store/save` also saves when somebody cancels the run was not tried. It can be, once `test-actions.yml` is on `main`: start it by hand and cancel it while a pipeline runs.
- Other repositories use the actions as `@main` until the tag `v1` exists (step 7).
- `rig proj sync` also tries to install pak from `r-lib.github.io`. The networks of agents block that host, which does no harm. On open networks it costs about a second. rig has no setting to leave it out.
- Composite actions, which bundle steps, cannot contain GitHub's background steps. Scripts must do that part.
- Other repositories get the actions as an archive of the whole repository, and GitHub stops at a link in it that leads nowhere. The tests here use the actions by their path and did not notice. `test-actions.yml` now looks for such links; the live tests of tarchive and crew.gha use the actions from outside.

## For step 3, tarchive

- The code of `bench/stores/tar_repository_actions_cache.R` and its imitation of GitHub's service went into the package. The files here stay, because the measurements used them.
- **Keep the text of the store functions stable.** targets saves it, and any change makes all targets out of date. The functions therefore only call the package.
- **Late objects:** see the bug in targets at the end of [decisions.md](decisions.md). Uploads wait until the object can be read, and say `consistent = TRUE`.
- `actions/targets-store/restore` passes on the token of the Actions cache, if asked (`cache-token: true`).
- To do after the first version: r-universe (step 7), the skill `targets-cloud-cas` (step 5).

## For step 4, crew.gha

What the test code in `bench/runners/` takes for granted, and the package must not:

- Paths begin with `bench/runners/`, in the workflows and in the tests.
- `worker.sh` asks GitHub for the job named `main`. If the job has another name, workers of a finished run go on trying until their time limit.
- `disturb.sh` and `summarise_run.sh` find worker runs by the end of their title, `for run <id>`, and by the file name `bench-runners-worker.yml`.
- `sbatch` starts the worker workflow on `$GITHUB_REF_NAME`. In a run for a pull request that is not a branch, so it will probably fail there. Not tested.
- The workflows hand `ACTIONS_RUNTIME_TOKEN` to all later steps. Only the store with one entry per target needs it.
- Port 5555, four workers per runner and `ubuntu-24.04-arm` are fixed values or defaults. Private runners have two processors.

Two rules of GitHub shape the package. A pipeline can start only a workflow of its own repository, so the worker workflow is copied into each project. And that workflow must be on the default branch, or have run once.

Cases that have to pass before the first release, with both connections. They exist as options of `bench-runners-pipeline.yml`, with results under these labels in `bench/runners/results/pipeline_*.csv`:

| Case | Label |
|---|---|
| One runner | `F-one-runner` |
| On demand | `F-demand-120` |
| Nothing to update: no extra runner starts | `F-unchanged-2` |
| Extra runners cancelled | `F-lose-worker` |
| Whole run cancelled, then continued | `F-cancelled`, `F-resumed` |
| Time limit reached, then continued | `F-limit`, `F-after-limit` |
| 10 MB per result | `F-10MB-tunnel` |

Also to do: try a second tunnel after a real failure of the first (so far it met only a fake one), and a summary on the run's page with failed targets, times and links to the worker runs.

## Traps

**GitHub**

- A workflow can be started by hand only if its file is on `main`. `--ref <branch>` then runs the branch's version.
- `parallel:` steps add to `PATH` in the order in which they finish. The tunnel programs therefore have a folder of their own, away from rig's R.
- The worker workflow needs `actions: read` and `GH_TOKEN`, or workers of a finished run go on trying to connect.
- A step that hits its time limit still lets later `if: always()` steps save the store.
- GitHub deletes artifacts after 90 days, logs too. `bench/packages/collect.R` reads artifacts: get them with `gh run download`.
- While `rcloud` was private, its runners had two processors, not four. `bench/logs/collect.R` marks those runs, and the comparison of tools leaves them out.

**Tunnels, crew and mirai**

- A new `trycloudflare.com` name that is looked up too early counts as missing for a minute. `host.sh` waits for it, and opens another tunnel if it never works.
- crew makes its certificate when the pipeline starts. Workers that start earlier cannot know it, so the fixed pool, still an option of `bench-runners-pipeline.yml`, runs only with `CREW_TLS=none`.
- A timeout in mirai is an integer with a class. Test it with `is_error_value()`, not `is.integer()`.
- A pipeline run gets a label of its own (`-f label=`), because `run("label")` in `report_data.R` finds it by that.

**The check, rig and the websites**

- `check/check.sh` copies the last commit of a repository. To test a change, commit it first, or copy the files to a folder outside git.
- `rig proj lock` in `bench/install/sets/*` also writes `.Renviron`, `.gitignore` and `.rvenvlib/`. Delete them there. The template needs them.
- rig's R for x86-64 crashes on an Apple computer under Rosetta. Test x86-64 on GitHub.
- The pages in `site/` stop with an error if a failed probe has no row in `failures.csv`, or a package that fails has none in `package_notes.csv`. That is on purpose: write down the reason.
- `site/wasm.qmd` compares two runs by their numbers, to show what V8's flags save.
- `runs.csv` exists twice, in `bench/logs/results/` and in `bench/repeatable/results/`. Look results up by topic, not by name alone.

## Known gaps

- terra reading a raster over the network, with conda-forge's packages, fails in some runs of Copilot's imitation. The cause is unknown. It never failed with rig's packages (`terra_remote_tif` in `bench/environments/results/capabilities.csv`).
- h3jsr crashes Node in webR before it gives any result.
- The site says that Claude and Copilot can reach Docker Hub and GitHub's registry by default. Whether R from an image is a good way there was not tried.
- "Not tested" in `site/methods.qmd` and `bench/runners/findings.md` lists the rest.
