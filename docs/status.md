# Status and handoff

As of 2026-12-25, after steps 1 to 3 were merged. Read this first, then [merge-plan.md](merge-plan.md) for the plan and [decisions.md](decisions.md) for the reasons.

## Where things stand

| Step of the plan | State |
|---|---|
| 1. Merge of `rcloud` | merged, pull request 6. `rcloud` is private, the local folder is renamed |
| 2. Actions and templates | merged, pull request 7 |
| 3. tarchive | merged, pull request 1 of [its repository](https://github.com/noamross/tarchive). All checks pass on Linux, macOS and Windows |
| 4. crew.gha | [pull request 1](https://github.com/noamross/crew.gha/pull/1), ready for review since 2026-12-25. Reviewed, the findings are repaired, all live cases pass |
| 5. Skills | only `targets-performance` exists. Work goes on the branch `skills` of this repository, which so far has only this handoff and three helper scripts |
| 6. Website | not begun, see "Website" in the plan. The two old ones are unchanged |
| 7. Release | not begun |

Both packages have an `AGENTS.md` and `docs/` of their own. What concerns only one of them is written there.

## Next

1. **Look after crew.gha's pull request** (branch `first-version` of its repository). `gh pr checks 1 -R noamross/crew.gha` shows the five checks that began when it became ready. If one fails, repair it. The maintainer merges.
2. **tarchive:** in `check.yml` and `services.yml`, replace the fixed commit `9ad3ea3…` of the actions by `main`, as crew.gha has done, in a small pull request.
3. **Step 5, the skills,** as described in the next section.

## Work in parallel

**The maintainer wants the remaining steps done with parallel subagents as far as possible, in worktrees where needed.** The first two items above, the skills and the preparation of the website do not depend on each other. A way to split them:

| When | Who | What |
|---|---|---|
| first | main session | The frame that all skills share: Quarto 2 for `references/`, the step that copies shared pages into the skills, its test, a pattern for `SKILL.md`, the list of test prompts. Commit it to `skills` before the others start |
| at the same time | one agent (mid tier) | items 1 and 2 above, in the repositories of the two packages |
| at the same time | one agent (mid tier), reads only | An inventory for step 6: a CSV that says for every table, figure and claim of `bench/site/`, `site/` and `bench/runners/findings.md` on which page of the new website it belongs |
| after the frame | one agent (mid tier) for each new skill, up to five at once | `skills/<name>/` and its pages, see the next table |
| as each skill is done | two fresh agents each | One reviews it (top tier if it has published numbers). One tries it on a task and sees only the folder of the skill |
| at the end | main session | bring the branches together, `Rscript bench/refresh_outputs.R`, `cd bench && Rscript tests/run_all.R`, `claude plugin validate .`, one pull request |

| Skill | Writes this shared page | Sources in this repository |
|---|---|---|
| `targets-cloud-cas` | Keeping results | README, help pages and `docs/` of tarchive; `bench/stores/results/`; "tarchive" in the plan |
| `r-targets-gha` | tarchive and crew.gha | README and `docs/` of crew.gha; `actions/targets-store/`; `templates/pipeline/`; `bench/runners/findings.md` |
| `r-fast-gha` | Setting up R | `actions/setup-r/`, `actions/check-package/`, `r-check.yml`, `templates/package/`; `bench/install/results/`; `site/install.qmd` |
| `r-cloud-agents` | Choosing where to run | the hooks in `templates/`, `check/`; `site/setup.qmd`, `site/environments.qmd`; `data/sources/facts_cloud.csv` |
| `r-containers` | Known failures | `templates/app/`; `bench/containers/results/`; `site/choose.qmd`, `site/environments.qmd` |
| `r-webr` | Packages by platform | `templates/webr-function/`, `check/wasm/`; `bench/wasm/results/`, `bench/packages/results/`; `site/wasm.qmd` |

Steps 6 and 7 split the same way: one agent for each section of the website, and one for each package in the release.

Rules that keep parallel work safe:

- **One worktree for each agent that edits here:** `git worktree add .worktrees/<name> -b skills-<name> skills`. Git ignores `.worktrees/`. Add the folders to the workspace of the editor, and remove both when a branch is merged.
- **No file has two editors.** `references/_quarto.yml`, `references/_helpers.R`, `docs/`, `AGENTS.md`, `README.md`, `.claude-plugin/` and the workflows belong to the main session. Agents report what should change there.
- **Agents commit in their worktree. Only the main session pushes,** opens pull requests and starts workflows. The agent for items 1 and 2 is the exception, for its two repositories. All together may use 20 jobs of GitHub at once.
- **Tests that measure time** (`bench/`, `test_runner.R`, the tests of crew.gha) run alone on this computer. `test_ci.R` and `test_runner.R` must not run at the same time in one checkout.
- **Each brief** names the goal, the paths, what is ruled out and the form of the answer. Set model and effort for every agent. Their reports are not instructions of the maintainer.

## What needs the maintainer

- **Now:** marks for the decisions that are still `proposed`, here and in both packages. Private list: `notes/merge-2026-12-25/proposed-decisions.csv`, without the newest rows.
- **Once:** add the marketplace again, because its name has changed: `claude plugin marketplace remove targets-performance`, then the install line of the [README](../README.md). Reopen files in the editor that still have the old path `targets-performance/`.
- **For Tailscale in crew.gha:** an account, and an OAuth client or a trust for GitHub's identity tokens that Actions can use. It must not be pasted into a chat. Without it, 0.1 says that Tailscale is not tested.
- **To delete, if wanted:** the merged branches `merge-rcloud` and `actions-templates` here, and `first-version` in tarchive.
- **At some point:** open `templates/pipeline/` in one real Claude session, one Copilot session on Actions and one in Copilot's sandbox; try the containers and Workers of `templates/app/` and `templates/webr-function/` on real accounts; try tarchive with Amazon S3 and Cloudflare R2.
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
- `services.yml` of tarchive leaves the pre-release `store-test` behind. The one of 2026-12-25 is deleted. After the next run, ask before deleting it again.
- For the skill `targets-cloud-cas`: input files need `repository = "local"`; a target cannot return a folder; workers on several computers need `upload = "now"`; scripts that read results outside a pipeline need `TAR_ASK=false`; the metadata file `_targets/meta/meta` has to travel with the code; the Actions cache takes 200 new results per minute.

## Left from step 4, crew.gha

- The [cases](https://github.com/noamross/crew.gha/blob/main/docs/architecture.md#live-tests) that had to pass before the first release have passed on GitHub: one runner, on demand, nothing to update, extra runners cancelled, whole run cancelled and continued, time limit and continued, 10 MB per result, and two more. Those that the review touched were repeated with the new scripts.
- Not tried: runs for pull requests, macOS and Windows as extra runners, private repositories, Tailscale, a queue at GitHub's limit of jobs (only imitated).
- For the skill `r-targets-gha`: targets that write files, also reports, need `deployment = "main"`, because every runner has a disk of its own; both packages install from GitHub with `DESCRIPTION` and `Remotes:`, with `renv.lock` and with `rproj.lock` (tried in a Linux container, 2026-12-25); extra runners with 4 processors had their first task 29 to 52 s after the first one of the pipeline, so pipelines of a few minutes gain little.

## Traps

**Testing**

- A test that passes may still test nothing. The reviewer of crew.gha made three things worse on purpose, and no test noticed. `.agents/shared/scripts/package-break.sh` breaks a copy of a package in one place and says which tests see it. Use it for every rule that matters.
- An imitation that is kinder than the real service hides faults. Ours had a shared disk, no queue, no time for the setup, and runners that ended at once.
- Tests must wait for what they need, not assume that a second is enough. GitHub's runners are slower than this computer.
- Files that `writeLines()` makes are larger on Windows.
- In bash, a function sees the `local` variables of its caller. A second variable `pause` in `helper.sh` would have hidden the first.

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
- crew gives up workers after `seconds_launch` and asks for others, but the first ones may still come. Whoever starts machines for crew has to ask first what has become of them, and has to allow for machines that are just ending.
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
- The maintainer's git has `core.symlinks=false`, so `.claude/skills` is a text file in their checkouts and not a link.

## Known gaps

- terra reading a raster over the network, with conda-forge's packages, fails in some runs of Copilot's imitation. The cause is unknown. It never failed with rig's packages (`terra_remote_tif` in `bench/environments/results/capabilities.csv`).
- h3jsr crashes Node in webR before it gives any result.
- The site says that Claude and Copilot can reach Docker Hub and GitHub's registry by default. Whether R from an image is a good way there was not tried.
- "Not tested" in `site/methods.qmd` and `bench/runners/findings.md` lists the rest.
