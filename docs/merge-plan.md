# Plan: r-cloud-pipelines

Approved on 2026-12-25. [status.md](status.md) says how far it is. The plan is compared with what was built at the end of each step, and changed where they differ. Last time: 2026-12-25, after the merge of steps 2 and 3 and the review of crew.gha.

## What we end up with

| Repository | Holds |
|---|---|
| `r-cloud-pipelines` | This repository, renamed. One plugin with seven skills, one website, reusable workflows, templates, all benchmarks. Issues #2 to #5 stay open and are not part of this plan |
| `tarchive` | R package: content-addressed stores for targets, local and remote, in layers |
| `crew.gha` | R package: a crew controller that adds GitHub runners while tasks wait |
| `rcloud` | Made private after its content has moved here |

Both packages go to `noamross.r-universe.dev`.

The decisions behind this plan are the rows of 2026-12-25 in [decisions.md](decisions.md), the approvals are in `AGENTS.md`.

## Layout

```
.claude-plugin/       plugin and marketplace, both named r-cloud-pipelines
skills/               the seven skills; each folder works alone
.agents/skills/       maintainer skill for refreshing results, not shipped
references/           Quarto sources of the skills' reference pages
actions/              setup-r, targets-store, check-package
.github/workflows/    reusable: r-check, r-env-check; own: tests, site, benchmarks
templates/            pipeline, package, app, webr-function
check/                tries a repository in imitated cloud environments
site/                 one website, from step 6 on; until then see "Website"
bench/<topic>/        every experiment, with its results in bench/<topic>/results/
data/sources/         facts_*.csv and values_*.csv: everything that comes from the web or a document
docs/                 decisions, architecture, status
```

New topics beside those that exist:

| Topic in `bench/` | Holds |
|---|---|
| `install/` | ways to install R and packages: recipes, package sets with their locks, pixi, prebuilt archives, which sources have binaries |
| `environments/` | what works in each environment, and a pipeline with a report that runs everywhere |
| `packages/` | the examples of 480 packages, natively and in webR |
| `containers/` | apps and jobs in containers, sizes of images, download times |
| `wasm/` | R in Node, Deno, Bun and edge workers |
| `runners/` | several GitHub runners for one pipeline: processors, tunnels, start-up, cost |
| `stores/` | keeping results between runs |
| `logs/` | the saved lines of GitHub's logs, and the script that turns them into results |

The topics that exist keep their paths, because the stored results on branch `bench-results` have the same ones.

The private, uncommitted notes stay where they are: `notes/` in this checkout and in that of `rcloud`. No step moves, publishes or deletes them.

## Skills

| Skill | Use it to | Our packages |
|---|---|---|
| `targets-performance` | Find out why a pipeline is slow and fix it. Unchanged | points to both |
| `targets-cloud-cas` | Keep, share or publish results outside one computer: between runs on machines that disappear, between colleagues, with a paper | tarchive |
| `r-fast-gha` | Get R and packages onto a GitHub runner in seconds: setup, choice of runner, package checks, minutes | |
| `r-targets-gha` | Run a targets pipeline on GitHub: keep results between runs, use several runners, survive time limits and cancelled runs | crew.gha, tarchive |
| `r-cloud-agents` | Make a repository work in the cloud sessions of Claude and Copilot | |
| `r-containers` | Run a pipeline, an API or a Shiny app on Cloud Run, Lambda or Cloudflare | |
| `r-webr` | Run R as WebAssembly in Node, Deno or an edge worker | |

`r-targets-gha` builds on `r-fast-gha`, but carries its own copy of the setup page, so that it works alone.

**Finding `targets-cloud-cas`.** Someone who runs targets in a container, on a runner or in an agent's session should get this skill together with the one for that machine. Its description therefore names the machines and the symptom, not only the technique. Draft:

> Keep, share or publish the results of R {targets} pipelines outside one computer, with content-addressed storage (CAS) and the tarchive package. Use when targets runs on an ephemeral machine (container, Docker, Cloud Run, Lambda, Cloudflare, GitHub Actions runner, Claude or Copilot cloud session, dev container, spot instance) and rebuilds everything each time or loses _targets; when laptops, colleagues and CI should reuse each other's results; when results go with a paper or release. Chooses and sets up a store: S3 or compatible (AWS, Cloudflare R2, Tigris), GitHub release files, Actions cache, a local folder, or layers of them. Covers credentials, uploads after the run, metadata in git, clean-up. Keywords: targets, tar_make, _targets folder, tar_repository_cas, tar_meta, repository, stateless, persist, restore, remote cache, shared cache, bucket, object storage, S3, R2, artifacts, reproducibility.

Each skill gets test prompts with the skills that they must load, alone and together. For example, "My targets pipeline runs in a container on Cloud Run and builds everything again each time" must load `targets-cloud-cas` and `r-containers`.

**Shared pages.** Six pages serve several skills. Each has one source in `references/`. The render step writes a copy into every skill that lists it, and a test fails when a copy is out of date. Copies are needed because the [Agent Skills specification](https://agentskills.io/specification) wants paths inside the skill's folder, and an [installed plugin](https://code.claude.com/docs/en/plugins/loading.md) loses files outside its own.

| Page | Skills |
|---|---|
| Setting up R | r-fast-gha, r-targets-gha, r-cloud-agents, r-containers |
| Choosing where to run | r-fast-gha, r-cloud-agents, r-containers, r-webr |
| Packages by platform | r-fast-gha, r-cloud-agents, r-containers, r-webr |
| Known failures | r-fast-gha, r-cloud-agents, r-containers, r-webr |
| Keeping results | targets-cloud-cas, r-targets-gha, targets-performance |
| tarchive and crew.gha | targets-cloud-cas, r-targets-gha, targets-performance |

Skills name each other, so that together they hand over, and alone they still work. `r-containers` says in one line that results vanish with the container, and names `targets-cloud-cas`.

## crew.gha: does it make sense?

Yes, as a small launcher plugin with a narrow purpose.

| For | Against |
|---|---|
| 97 tasks took 6:22 min on one runner and 2:17 to 2:38 with three more on demand | Billed minutes rose from 7 to 12. Public repositories pay nothing, private ones do |
| When nothing is outdated, no extra runner starts | Pipelines of a few minutes gain little: an extra runner needs about 16 s to its first task |
| When runners vanish, crew starts new ones and repeats their tasks | The free Cloudflare tunnel comes without any guarantee |
| crew 1.3.3 asks a plugin for one method, `launch_workers(call, n)` | crew changed its launcher interface several times in 2025 |

Sources: `bench/runners/results/pipeline_*.csv` and `bench/runners/findings.md`, 2026-12-25; the source of crew 1.3.3.

The package is written (pull request 1 of its repository) and works on GitHub: 48 tasks of 20 s took 98 s with three extra runners that came on demand, and 242 s on one runner (runs 51888495982 and 51888829668 of `noamross/crew.gha`, 2026-12-25). Its own `docs/` describe it. This section keeps the reasons.

The plugin replaces the stand-in for Slurm's `sbatch`, its lock files and process counting, and the dependency on crew.cluster. The separate script for plain mirai goes too: `controller$map()` does the same and also replaces lost runners.

**For the user:** `crew_controller_gha(workers = 16)` in `_targets.R`. On a laptop it gives local workers, so the file is the same everywhere. `use_crew_gha()` writes two short workflow files. `workers` is the largest number at once, and `local` says how many of them run on this machine, by default one per processor.

**How it behaves:**

- The tunnel opens only when extra runners are needed, in a background process, so that crew does not wait for it. A tunnel whose name does not work after 30 s is replaced, twice at most. If that fails too, a warning goes to the run's log, and the pipeline goes on with the local workers. A later request tries again.
- The number of workers follows the processors of each machine, counted while it runs: runners of public repositories have more than those of private ones, and other labels have other sizes (maintainer).
- At the end, runners that are still being set up are cancelled. The page of the run links to the extra runners.
- crew counts a worker as lost if it does not connect within `seconds_launch` (180 s), but a runner that waits for a free machine or installs packages still comes. So the plugin asks GitHub first what has become of its runners, never has more of them than `workers` allows, and waits longer and longer after failures. Tasks do not wait for runners while there is room on this one.
- Extra runners check out the commit of the pipeline, also if somebody has pushed another one since.
- Every runner has a disk of its own. Targets that write files, also reports, therefore need `deployment = "main"`. The docs say so prominently, because the package cannot see it before a target fails.
- Traffic stays encrypted with crew's own TLS, as in the prototype. The tunnel's address is in no log.
- All results go to the main runner, which needs `storage = "main"` and `retrieval = "main"`. The template sets both, and the controller stops with an error if extra runners are allowed without them.

**Two ways to connect:**

| | Cloudflare quick tunnel, the default | Tailscale |
|---|---|---|
| Needs | nothing | an account, and an OAuth client or GitHub's identity token for it |
| Who can join | whoever knows the address | machines of the private network |
| Dependability | no guarantee | made for lasting use |
| Limits | | the free plan has a monthly number of minutes for short-lived machines (`net_ts_free_ephemeral_min` in `data/sources/values_runners.csv`) |

The code for Tailscale is there, but it has never run on GitHub: that needs the maintainer's account.

**It is not for** confidential data over the Cloudflare tunnel, because whoever knows its address can join the pool. Nor for large results, because all of them pass through one runner, unless a store of tarchive takes them from the workers directly. In a test with 48 results of 10 MB that was hardly faster: 107 s instead of 112 s (runs 51892620476 and 51891300599 of `noamross/crew.gha`, 2026-12-25).

## tarchive

```r
tar_option_set(repository = tar_cas_layered(
  cas_local(),
  cas_actions_cache(),
  cas_s3(bucket = "my-results")
))
```

1. **One definition on every machine.** targets rebuilds everything when the text of `repository` changes, but not when the same text finds its files elsewhere (`bench/stores/results/store_checks.csv`). So each layer decides at run time whether it can be used: the Actions cache only inside a job, S3 only with credentials. Unavailable layers are skipped with a message.
2. **Thin functions.** targets saves the text of the store functions. They only call the package, so an update of tarchive does not rebuild anything.
3. **Read from the nearest layer,** and copy what came from afar into the nearer ones.
4. **No secrets in the definition,** because targets writes it to disk.
5. **Limits, if wanted,** as in the package cachem: `max_size`, `max_days` and `max_n` for each layer (maintainer). At the end of a run that built something, the oldest results beyond them go. What the pipeline uses or still has to send always stays.

### Layers

| Layer | Good for | Limits |
|---|---|---|
| `cas_local()` | speed, work without a network, several branches of one project | one computer |
| `cas_s3()` | sharing between laptops, GitHub and colleagues | needs an account and a key |
| `cas_actions_cache()` | a few large results between runs on GitHub | cannot be read from a laptop; deleted after 7 days without use; 200 uploads a minute for the whole repository, shared with all other caches; needs a token that only an action can pass on, which `targets-store` does if asked |
| `cas_release()` | publishing finished results | 2 GiB per file, 1,000 files per release, about 500 uploads an hour |

For most pipelines that run only on GitHub, the plain `_targets/` folder in the cache stays the better choice. With up to 501 MB of results, restoring, running and saving took at most 9 s. One entry per result was up to 4 s faster with large results of which few had changed, and up to 3 minutes slower with 500 small ones, because each is stored and read back by itself (`bench/stores/results/keep.csv`).

### Uploads and pipeline time

Measured from GitHub's runners to the Actions cache (`bench/stores/results/store.csv`, medians and ranges, 2026-12-25):

| Size | Upload |
|---|---|
| 1 MB | 0.5 s (0.2 to 0.8) |
| 20 MB | 1.2 s (0.4 to 1.3) |
| 200 MB | 3.1 s (2.5 to 29) |

- **Many small results suffer most.** A first run with 500 results of 10 kB and one of 25 MB took 171 s with one entry per result, and 4 s with the folder.
- **A laptop suffers with large ones.** Over a line with 20 Mbit/s, 200 MB take 80 s (calculated, not measured).
- **With crew.gha, uploads would stop everything,** because the main process stores all results.

So by default the pipeline does not wait. Results go to the local layer at once, and a list on disk names what is still to be sent. `upload =` in `tar_cas_layered()` says when that happens:

| `upload =` | Results are sent | For |
|---|---|---|
| `"after"`, the default | by themselves at the end of `tar_make()`, several files at a time, also when a target failed | most projects |
| `"background"` | by a second process while targets works, the rest at the end | long runs, large results |
| `"now"` | inside each target, which waits | machines that can stop at any moment |
| `"manual"` | when you call `cas_push()` | slow or metered connections |

- What was not sent stays on the list, as long as the disk exists. The next run or `cas_push()` sends it.
- crew workers on the same machine write into the same local layer and know the mode. Workers on other machines send at once, and their target fails if they cannot, because the result would be lost.
- The mode is not part of the definition that targets compares, so changing it rebuilds nothing.
- targets has no hook for the end of a run. The store hangs its last work on the function of targets that runs the pipeline (`on.exit`), also with `tar_make(callr_function = NULL)`. The finalizer that was planned at first crashed R, because the objects of mirai are gone by then. The work is done after a normal run and after a failed target, but not for `tar_manifest()` or `tar_outdated()`, and not by a second `tar_make()` that targets refuses.
- After Ctrl-C and after a kill, results are in the local layer and on the list, and the next run sends them (tried with targets 1.12.1 on a Mac, 2026-12-25). On GitHub a cancelled job loses its disk too.
- After one file has failed with all attempts, the others wait for the next time. Otherwise a service that is down would hold up the end of the run for each of them.
- An upload that fails at the end cannot make `tar_make()` fail: it printed the error and ended with status 0. On GitHub, a last step with `if: always()` therefore calls `cas_push()`. It sends what is missing, also after a cancelled run, and fails if it cannot.
- Whoever shares `_targets/meta/meta` through git must send the results first. A colleague whose metadata names results that are not in the cloud yet builds them again. `cas_status()` says what is missing.
- mirai starts the processes that send, and hands out one file at a time. paws sends one file at a time, so more processes are faster. The list on disk stays behind it, because mirai's own is gone when the first process ends.
- targets 1.12.1 gives up on an object that appears late, if the store has a `list` function and says `consistent = FALSE`. Each layer therefore waits until its upload can be read, and says `consistent = TRUE`.

### Tests

- **S3:** the tests start [versitygw](https://github.com/versity/versitygw) on the same machine and stop it afterwards. Where the program is missing, they are skipped. CI downloads it as one file, with a fixed version and checksum; on a Mac, `brew install versitygw` does it. This needs no account and no secret. Version 1.12.0 passed 19 of 19 checks with paws.storage 0.11.0 on 2026-12-25, among them multipart uploads, wrong keys, wrong checksums and `If-None-Match`.
- **Actions cache and releases:** an imitation of the service first, as `bench/tests/mock_cache_service.R` already is for the cache. Then real ones: `services.yml` in the repository of tarchive runs one pipeline with each way to upload, and a second machine must find everything done. This computer has read the results of such a run through a release (2026-12-25).
- **Not covered:** AWS and R2 themselves. The README says so until somebody has tried them.

### Later, but prepared

- `{relic}` needs objects by key, outside a pipeline. `cas_exists()` and `cas_download()` are therefore exported.
- A read-only layer for HTTP (Zenodo), and packing small results into one file for releases.
- `cas_purge()` deletes by age, size, number, key and use. It is part of 0.1.

## What does not become a package

| Function | Home | Why |
|---|---|---|
| Repository setup: `setup.sh`, agent hooks, workflows | `templates/`, copied by a small script or by a skill | Files to own and edit, not functions to call |
| The two workflow files of crew.gha | `use_crew_gha()` in crew.gha | They must match the package version |
| Profiling scripts of `targets-performance` | the skill | They run without an installation |
| Trying a repository in imitated environments | reusable workflow `r-env-check.yml` | Needs Docker, not R |

## Reusable workflows and templates

Other repositories use them as `noamross/r-cloud-pipelines/actions/setup-r@v1`. GitHub downloads the whole repository for that; the archive would be about 3 MB. The tag `v1` comes with step 7. Until then they are used as `@main`.

- **`actions/setup-r`:** rig, R and packages from `rproj.lock`, `renv.lock` or `DESCRIPTION`. With `r-version` always from `DESCRIPTION`.
- **`actions/targets-store`:** restores and saves `_targets/`, and other files that `also` names. It skips the save when nothing changed, and fails if the entry is not there afterwards or a saved store cannot be downloaded. On the page of the run it says what was built, what failed and what took longest.
- **`r-check.yml`:** `R CMD check`, quick or full. `actions/check-package` is the check alone.
- **`r-env-check.yml`:** exists.
- **The work of an extra runner** is an action in the repository of crew.gha, `noamross/crew.gha/worker`. GitHub prints the inputs of a reusable workflow, and the address of the tunnel must stay out of the log.

Templates: `pipeline`, `package`, `app` (API or Shiny in a container) and `webr-function`.

## Website

**The website comes last.** It has to describe the functions of tarchive and crew.gha, so its content is not touched before the packages are built and the skills are revised (maintainer, 2026-12-25). Until then the two old sites stay as they are: `bench/site/` is published after each benchmark run, `site/` (from `rcloud`) is not published. Both render from this tree with the same text, tables and figures as before.

Then one website replaces both, organised by the topics of the skills. It merges their content and that of `bench/runners/findings.md`, and says everything only once. No measurement gets lost.

| Section | Pages | Content from |
|---|---|---|
| Start | what do you want to do, the main results, how far to trust them, the plugin for agents | `site/index.qmd` ("In short", "How far to trust this"), `findings.md` ("In short"), `bench/site/index.qmd` |
| Faster pipelines | overview; the seven guides | `bench/site/index.qmd` (guides, largest gaps, how to read), `bench/site/guide-*.qmd` |
| Keep and share results | which store for which case, layers, uploads, publishing | tarchive; `bench/stores/results/`; `findings.md` (keeping and moving results); the part on content-addressed stores in `guide-iteration.qmd`; `container_dev.csv` (R2) |
| R on GitHub Actions | setup in seconds; install or prebuild; processors; checks of packages | `site/index.qmd` (chart of tools, options), `install.qmd`, `environments.qmd` (runners), `findings.md` (processors), `choose.qmd` (developing a package) |
| Pipelines on GitHub Actions | one runner that keeps its results; several runners | crew.gha; `findings.md` (setups, cost, timeline, how it works, tunnels, security, what breaks, limits) |
| Claude and Copilot | hosts to allow, hooks, what works, what to tell the agent | `setup.qmd`, `environments.qmd` |
| Containers | images and jobs; APIs and Shiny apps | `choose.qmd`, `environments.qmd` (Cloudflare Containers, other platforms), `install.qmd` (when to prebuild) |
| WebAssembly | R in Node, Deno and edge workers | `wasm.qmd` |
| Reference | set up a repository, choose where to run, environments, what works where, packages | the pages of the same name; "What goes wrong" of `site/index.qmd` |
| Benchmarks | one page per topic, run status | `bench/site/` |
| Methods | how everything was measured, terms, sources | `methods.qmd`, `findings.md` |

- **For agents:** `llms-txt: true` writes `llms.txt`, a Markdown copy of each page and `llms-full.txt`. Each page gets a `description:`, which becomes its line in `llms.txt`.
- **To correct on the way:** `bench/site/index.qmd` and `status.qmd` still call the benchmarks weekly. They run monthly.

**Quarto 2** (command `q2`) works, after small corrections. In a trial with q2 2.0.55 on 2026-12-25, 14 of the 26 pages of both sites rendered unchanged. After corrections in about 60 places, 31 of them links written in the same way, all 26 did, with the same number of tables, figures, headings and captions as with Quarto 1. The two sites took 2 to 3 s and 7 to 9 s, instead of 14 s and 41 s. The maintainer's private notes list the corrections (`notes/quarto-2-migration.md`) and get every new problem that comes up.

- **The way back stays open.** Quarto 1 renders the corrected sources too. We allow both versions in `quarto-required` until Quarto 2 is released, because its release notes still say "not ready for production use".
- **We use a fixed version,** because a new one comes every few days, and `q2 render --strict`, because q2 leaves out pages that it cannot read.
- **To check by eye:** the theme looks different, and quotation marks in code inside tables become curly.
- **The pages of the skills** are shipped as Markdown. There, q2 drops the title and breaks the lines differently, so their text has to be compared with that of Quarto 1. This was not part of the trial.

## GitHub Actions minutes

[Standard runners are free in public repositories](https://docs.github.com/en/billing/concepts/product-billing/github-actions), and all four repositories are public. So these runs should not cost money or use up the plan's minutes. What they do use is the limit of jobs at once for the whole account: 20 on the Free plan, 5 of them on macOS.

Used so far, in whole minutes per job (GitHub's API, 2026-12-25): 9,794 for this repository since 2026-11-03, and 2,343 for `rcloud`, all on 2026-12-25. The last full benchmark run took 1,143 minutes: 82% for the benchmarks, 17% for installing packages, and 228 minutes for the four R-devel jobs alone.

| Where | When | What |
|---|---|---|
| tarchive, crew.gha | every push | `R CMD check` on Linux with the current R |
| | pull request that is not a draft | also macOS, Windows, and Linux with R-devel and the previous R |
| r-cloud-pipelines | push | only the tests of what changed |
| | push to `main` that touches the site or its data | build and publish the site |
| | monthly, if versions changed | benchmarks, without R-devel |
| | by hand | R-devel, cloud and parallel benchmarks |

R comes from rig: 6 s for R and 146 packages, against 102 s with `r-lib/actions` and a full cache (`bench/install/results/installs.csv`). That was measured on Linux only. macOS and Windows are tested first and keep `r-lib/actions` if rig fails there. The packages get no workflow for pkgdown: r-universe shows manual and articles.

## Steps

| | Step | Done when |
|---|---|---|
| 1 | **Merge.** Import the files of `noamross/rcloud`: branch `ci-bench` at 9621d6e, and from branch `gha-parallel` at fcfcd5d its folder and its four workflows. One tree, one set of docs and sources. Save the log extracts of the parallel runs, which have none yet. Give the repository and the plugin the new name. Only then make `rcloud` private | all tests pass, the tables that are made from logs do not change, and both old sites render with the same text |
| 2 | **Actions and templates.** `setup-r`, `targets-store`, `r-check`, the templates `package`, `app` and `webr-function` | the actions pass on three systems |
| 3 | **tarchive 0.1,** with all four stores and all four ways to upload | checks pass, one pipeline shares a store between this computer and GitHub through a release, and the time that each way costs is measured |
| 4 | **crew.gha 0.1,** with the Cloudflare tunnel and Tailscale | the seven cases in `docs/status.md` pass with both |
| 5 | **Skills.** Shared pages, six new skills, links to the packages, Quarto 2 for all pages | the test prompts load the right skills, and each skill passes a trial by an agent that sees only its folder |
| 6 | **Website.** One site by the topics of the skills, with Quarto 2, in place of the two old ones and the report on several runners | every page builds, links are checked, no measurement of the old sites is lost, published |
| 7 | **Release.** r-universe, plugin 1.0, tag `v1` | installed from scratch on a clean machine |

Each step ends with a pull request that the maintainer merges. It is a draft while work on it goes on, and becomes ready for review as soon as it can be merged: reviewed, checks pass, final text (maintainer). In tarchive and crew.gha that step also starts the checks on macOS, Windows, R-devel and the previous R, which then have to pass too. The order of the merges is 2, 3, 4: the workflows that crew.gha writes use the actions of step 2 as `@main`. The packages themselves did not wait for that, their own workflows use the actions at a fixed commit.

Step 4 needs a Tailscale account from the maintainer, and access to it for Actions. Its two connections are timed as a test of the package, not as a benchmark. Without the account, 0.1 comes with the Cloudflare tunnel tested and Tailscale marked as not tested.

**Steps 4 to 7 are done with parallel subagents as far as possible,** in worktrees where several would edit the same repository (maintainer, 2026-12-25). [status.md](status.md#work-in-parallel) says how to split them.

Tests are written before the code. Before each pull request is ready, a reviewer without this history reads the result. After each step, `status.md`, `decisions.md` and this plan are brought up to date, so that a fresh session can continue from them.

## Taken over from the handoffs

| Item | From | Step | State |
|---|---|---|---|
| Merge `ci-bench`, turn on Pages | rcloud | | replaced by the import |
| Rows still marked `proposed` in the three decisions files (13, 6 and 33): one list for approval | all | 1 | waits for the maintainer's marks |
| Run the groups `check` (with the missing row `copilot-r`) and `containers`, save the results | rcloud | later | no measurement is repeated for now, see the open questions |
| Run `check/test.sh` on x86-64 | rcloud | 2 | done, `test-check.yml` |
| A fresh look at `check/check.sh` | rcloud | 2 | done |
| Compare checksums of downloaded programs | both | 2 | done |
| Windows, and packages from GitHub or R-universe, were not tested | rcloud | 2 | done, `test-actions.yml` |
| Check that the store was saved, one run at a time, time limit | gha-parallel | 2 | done, `actions/targets-store/` |
| Summary on the run's page: failed targets, times, links | gha-parallel | 4 | done, `actions/targets-store/save` and crew.gha |
| Runs for pull requests: `GITHUB_REF_NAME` is not a branch there | gha-parallel | 4 | crew.gha uses the branch of the pull request; not tried on GitHub |
| What the test code takes for granted: paths, the job name `main`, the folder in `setup.sh`, tokens for all steps, four processors | gha-parallel | 4 | done in crew.gha |
| Try the second tunnel after a real failure of the first | gha-parallel | 4 | happened in a live test and showed a fault, which is repaired |
| Real sessions of Claude and Copilot, a real Cloudflare account | rcloud | maintainer | open |
| Comments that still call the benchmarks weekly | this repository | 1, on the website 6 | open on the website |
| Pruning, terra over the network, h3jsr | all | later | open |

Open questions are in `docs/decisions.md`.
