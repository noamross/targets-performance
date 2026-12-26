# Status and handoff

As of 2026-12-25. Read this first, then [merge-plan.md](merge-plan.md) for the plan and [decisions.md](decisions.md) for the reasons.

## Where things stand

| Step of the plan | State |
|---|---|
| 1. Merge of `rcloud` | done, pull request 6. `rcloud` is private, the local folder is renamed |
| 2. Actions and templates | pull request 7, reviewed, all checks pass. It waits for the merge |
| 3. tarchive | pull request 1 of [its repository](https://github.com/noamross/tarchive/pull/1): reviewed twice, tested with GitHub's releases and Actions cache |
| 4. crew.gha | pull request 1 of [its repository](https://github.com/noamross/crew.gha/pull/1): all cases below pass with the Cloudflare tunnel. Tailscale waits for an account |
| 5. Skills | only `targets-performance` exists. Next step |
| 6. Website | not begun, see "Website" in the plan. The two old ones are unchanged |
| 7. Release | |

Both packages have an `AGENTS.md` and `docs/` of their own. What concerns only one of them is written there.

## What needs the maintainer

- **Now:** the merges, in this order: pull request 7 here, 1 in tarchive, 1 in crew.gha. The workflows that crew.gha writes use the actions here as `@main`. Also marks for the decisions that are still `proposed`.
- **Once:** add the marketplace again, because its name has changed: `claude plugin marketplace remove targets-performance`, then the install line of the [README](../README.md).
- **For Tailscale in crew.gha:** an account, and an OAuth client or a trust for GitHub's identity tokens that Actions can use. It must not be pasted into a chat. Without it, 0.1 says that Tailscale is not tested.
- **At some point:** open `templates/pipeline/` in one real Claude session, one Copilot session on Actions and one in Copilot's sandbox; try the containers and Workers of `templates/app/` and `templates/webr-function/` on real accounts.
- **Later:** new benchmarks and repeated ones. Both are [open questions](decisions.md#open-questions).

## Left from step 2

- `targets-store/save` also saves when somebody cancels the run or when the step of the pipeline reaches its time limit (tried in the live tests of crew.gha, 2026-12-25).
- Other repositories use the actions as `@main` until the tag `v1` exists (step 7).
- `rig proj sync` also tries to install pak from `r-lib.github.io`. The networks of agents block that host, which does no harm. On open networks it costs about a second. rig has no setting to leave it out.
- Composite actions, which bundle steps, cannot contain GitHub's background steps. Scripts must do that part.
- Other repositories get the actions as an archive of the whole repository, and GitHub stops at a link in it that leads nowhere. The tests here use the actions by their path and did not notice. `test-actions.yml` now looks for such links; the live tests of tarchive and crew.gha use the actions from outside.

## Left from step 3, tarchive

- The code of `bench/stores/tar_repository_actions_cache.R` and its imitation of GitHub's service went into the package. The files here stay, because the measurements used them.
- **Keep the text of the store functions stable.** targets saves it, and any change makes all targets out of date. The functions therefore only call the package.
- Amazon S3 and Cloudflare R2 themselves are not tested, only versitygw.
- For the skill `targets-cloud-cas` (step 5): input files need `repository = "local"`; workers on several computers need `upload = "now"`; scripts that read results outside a pipeline need `TAR_ASK=false`; the metadata file `_targets/meta/meta` has to travel with the code.

## Left from step 4, crew.gha

- The cases that had to pass before the first release have passed on GitHub: one runner, on demand, nothing to update, extra runners cancelled, whole run cancelled and continued, time limit and continued, 10 MB per result. Two more: runners with fewer processors than supposed, and workers that share a store of tarchive. The [results](https://github.com/noamross/crew.gha/blob/main/docs/architecture.md#live-tests) are in the package's docs.
- Not tried: runs for pull requests, macOS and Windows as extra runners, private repositories, Tailscale.
- After the merges, both packages and their workflows for tests can use `@main` and `noamross/tarchive` instead of a fixed commit and the branch.
- For the skill `r-targets-gha` (step 5): both packages install from GitHub with `DESCRIPTION` and `Remotes:`, with `renv.lock` and with `rproj.lock` (tried in a Linux container, 2026-12-25). Extra runners with 4 processors had their first task 29 to 52 s after the first one of the pipeline, so pipelines of a few minutes gain little.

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
- Two programs that write into the same log file leave null bytes in it when the second one starts it anew. GNU `grep` then finds "binary file matches" and prints nothing. That is why the second tunnel of crew.gha did not work at first.
- `R CMD check` hides `Rscript` on Linux, and with `--as-cran` it allows two processors. Tests that start processes have to undo both.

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
