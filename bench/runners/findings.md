# Parallel R on GitHub Actions: findings

2026-12-25

- [In short](#in-short)
- [Three setups](#three-setups)
- [Speed and cost](#speed-and-cost)
- [How it works](#how-it-works)
- [What an existing pipeline has to
  change](#what-an-existing-pipeline-has-to-change)
- [Processors](#processors)
- [Connecting the runners](#connecting-the-runners)
- [Security](#security)
- [Keeping results between runs](#keeping-results-between-runs)
- [Moving results during a run](#moving-results-during-a-run)
- [When something breaks](#when-something-breaks)
- [Logs and monitoring](#logs-and-monitoring)
- [Limits](#limits)
- [Reproducibility, scalability,
  maintenance](#reproducibility-scalability-maintenance)
- [What comes next](#what-comes-next)
- [Not tested](#not-tested)

These are the findings of tests that ran one R pipeline on several
GitHub Actions runners. All measurements are from 25 December 2026, on
standard GitHub-hosted runners. This repository is public, so its
runners have 4 processors; in a private repository they have 2. Each
figure comes from one run unless a range or a number of pairs is given,
so treat small differences as noise.

## In short

- **Several runners can work as one pool, with existing packages.** The
  main runner runs the pipeline. The others connect to it through a
  tunnel and serve as crew or mirai workers. The same `_targets.R` runs
  on a laptop, and environment variables choose the workers and the
  store.
- **Extra runners save time, not minutes.** The test pipeline took 6:22
  minutes on one runner. With three more from the start it was 3.0 times
  as fast, and with three more on demand 2.4 to 2.8 times. The billed
  minutes rose from 7 to 12.
- **Begin with one runner that keeps its store between runs.** With 477
  MB of results and nothing to update, a run needs 6 seconds besides
  setting up R.
- **Set `OMP_NUM_THREADS=1`.** With four R processes on a runner, this
  made matrix-heavy tasks 10 times as fast on `ubuntu-latest` and 1.6
  times on `ubuntu-24.04-arm`.
- **The tunnel is the weak point.** Only Cloudflare’s gave a usable
  speed between all pairs of runners. It is free, needs no account, and
  comes without any guarantee.
- **The address of the tunnel is a password.** Whoever knows it can join
  the pool while the pipeline runs, see its data, and send back results.

## Three setups

|  | One runner | Fixed pool | On demand |
|----|----|----|----|
| Extra runners | none | a job matrix in the same workflow | started by the pipeline while tasks wait |
| Suits | short pipelines, or few outdated targets | many tasks at once nearly all the time | work that varies, or is often up to date |
| When nothing is outdated | cheap | all runners start for nothing | no extra runner starts |
| When extra runners are cancelled |  | the pool stays smaller | crew starts new ones, plain mirai does not |
| Token permission | read | read | `actions: write` |
| Worker logs | in the run | in the run | in separate workflow runs |

Three setups for the same pipeline code

On demand is the better default for parallel runs. It took 11 to 31
seconds longer than the fixed pool here. With an up-to-date store it
started no extra runner, and [the whole
job](https://github.com/noamross/rcloud/actions/runs/51854838462) took
15 seconds.

## Speed and cost

| Setup | R workers | Pipeline (min:s) | Runner minutes | Minutes billed | Processor time used |
|:---|---:|---:|---:|---:|---:|
| [One runner](https://github.com/noamross/rcloud/actions/runs/51850938793) | 4 | 6:22 | 6.6 | 7 | 90% |
| [Three more, fixed pool](https://github.com/noamross/rcloud/actions/runs/51850989033) | 16 | 2:07 | 9.2 | 12 | 66% |
| [Three more on demand, stop after 120 s without tasks](https://github.com/noamross/rcloud/actions/runs/51851160512) | 16 | 2:17 | 8.8 | 12 | 66% |
| [Three more on demand, stop after 15 s without tasks](https://github.com/noamross/rcloud/actions/runs/51851113051) | 16 | 2:38 | 9.1 | 12 | 66% |
| [Three more on demand, plain mirai script](https://github.com/noamross/rcloud/actions/runs/51851285445) | 16 | 2:13 | 9.0 | 12 | 65% |
| [Three more on demand, all `ubuntu-latest`](https://github.com/noamross/rcloud/actions/runs/51851514456) | 16 | 2:30 | 9.8 | 12 | 68% |
| [Twelve `ubuntu-slim` on demand](https://github.com/noamross/rcloud/actions/runs/51851689256) | 16 | 3:15 | 39.8 | 52 | 59% |

The same 97 tasks in seven setups, on `ubuntu-24.04-arm` unless stated:
48 tasks of 15 s, one of 30 s, then 48 of 15 s again. Each job is billed
in whole minutes; public repositories pay nothing. Processor time used
is the time spent on tasks as a share of all processor time of the
runners. Source: `results/pipeline_*.csv`, 25 December 2026.

- **An extra runner needs about 16 seconds from request to first task.**
  GitHub starts the job after 7–9 seconds. The rest is R, the packages
  and the tunnel.
- **Runners that stop too soon cost time.** With a limit of 15 seconds
  without tasks, the extra runners stopped during the single 30-second
  task in the middle and had to be started again. The pipeline took 21
  seconds longer than with 120 seconds, for the same 12 billed minutes.
- **Where minutes cost money, let runners stop after 30 to 60 seconds
  without tasks.** In a [simple model](experiments/idle_model.R) with
  these start-up times, that is never more than 0.9 billed minutes per
  runner worse than the best choice; five minutes can be 4.8 worse. In a
  public repository, take a long limit.
- **`ubuntu-slim` is no bargain.** Twelve of them have as many
  processors as three arm runners, but were slower, and per task they
  cost more than arm (see [Processors](#processors)). Their jobs end
  after 15 minutes.
- **A job matrix does not put runners closer together.** Two runners of
  the same matrix were in the same region in 11% of 724 pairs, other
  runners with the same label in 11%.

<div id="fig-timeline">

<img src="figures/fig-timeline-1.png"
data-fig-alt="Timeline with one panel per setup. On one runner, four rows of tasks fill more than six minutes. With a fixed pool, sixteen rows finish in about two minutes, and most rows are empty in the middle while a single task runs. On demand, the twelve rows of the extra runners begin about sixteen seconds later than those of the main runner."
alt="Timeline with one panel per setup. On one runner, four rows of tasks fill more than six minutes. With a fixed pool, sixteen rows finish in about two minutes, and most rows are empty in the middle while a single task runs. On demand, the twelve rows of the extra runners begin about sixteen seconds later than those of the main runner." />

Figure 1: When each R worker had work, in three setups. Each row is one
worker, each bar one task, and the grey bands show how long a runner was
paid for. Source: results/pipeline\_\*.csv, 25 December 2026.

</div>

## How it works

``` mermaid
flowchart LR
  subgraph main [Main runner]
    T[targets or mirai] --> D["listens on 127.0.0.1:5555"]
    L[4 R workers] --> D
    S[(store on disk)] --- T
  end
  subgraph more [Extra runners]
    W[4 R workers each] --> F["127.0.0.1:5555"]
  end
  F -- tunnel --> D
  T -. "asks for runners" .-> G[GitHub]
  G -. "starts" .-> more
  S <-. "kept between runs" .-> C[(Actions cache)]
```

1.  The main runner opens a tunnel to its own port 5555 and starts the
    pipeline. GitHub’s new [parallel
    steps](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax#jobsjob_idstepsparallel)
    set up R and the tunnel at the same time.
2.  On each extra runner, the tunnel program makes port 5555 lead to the
    main runner. Workers connect to it as if it were local, so the R
    code knows nothing about the network.
3.  For runners on demand, crew uses its controller for Slurm clusters.
    In place of Slurm’s `sbatch` it calls a [short shell
    script](experiments/sbatch), which starts workers on the main runner
    first and then asks GitHub for more runners. mirai uses the same
    script. A launcher package of our own was not needed.
4.  Results go back to the main runner’s disk, so there is nothing to
    merge at the end.

## What an existing pipeline has to change

- **Workers must not expect a shared disk.** By default, targets lets
  each worker read and write the store itself. With workers on other
  runners, set `storage = "main"` and `retrieval = "main"`, unless
  results go to a [content-addressed
  store](#keeping-results-between-runs).
- **The controller comes from the environment.** A [function of about 30
  lines](experiments/pipeline/R/pipeline_controller.R) returns no
  controller, local workers, or the pool, depending on `CREW_WORKERS`
  and `SUBMIT`. On a laptop nothing else changes.
- **Targets with `format = "file"` need `deployment = "main"`,** because
  the file would stay on the worker’s disk.
- **Large branches should stay a list** (`iteration = "list"`). In
  [two](https://github.com/noamross/rcloud/actions/runs/51848192062)
  [early
  tests](https://github.com/noamross/rcloud/actions/runs/51848881088),
  one step merged up to 500 MB of results into one vector, and GitHub
  shut the runner down, probably for lack of memory.
- **R and packages come from a lock file,** so that all runners have the
  same versions.

## Processors

| Runner | Processor | Tasks per minute, whole runner | USD per 10,000 tasks, private repository |
|:---|:---|---:|---:|
| `ubuntu-24.04-arm` | Neoverse-N2 | 2148–2245 | 0.045–0.047 |
| `ubuntu-24.04-arm` | Neoverse-V3 | 3457 | 0.029 |
| `ubuntu-latest` | AMD EPYC 7763 | 1264 | 0.095 |
| `ubuntu-latest` | AMD EPYC 9V45 | 2365 | 0.051 |
| `ubuntu-latest` | Intel Xeon 6975P-C | 1864 | 0.064 |
| `ubuntu-slim` | AMD EPYC 7763 | 359–379 | 0.053–0.056 |

Model fits and matrix algebra with one R process per processor (two on
`ubuntu-slim`) and `OMP_NUM_THREADS=1`. Private runners have half the
processors of the ones measured (`ubuntu-slim` has one in both), so the
price assumes half the speed. Sources: `results/cpu.csv`, 25 December
2026; [GitHub’s
prices](https://docs.github.com/en/billing/reference/actions-runner-pricing).

- **You cannot choose the processor.** `ubuntu-latest` did anything from
  1264 to 2365 tasks per minute.
- **Arm runners have real cores.** Going from two to four R processes
  gave 1.9–2.0 times the speed there, but only 1.1–1.2 times on x64,
  where two processors share a core. One R process per processor was
  still the best choice on both.
- **On `ubuntu-slim`, two R processes did 1.2–1.5 times as much as
  one,** although it has a single processor.
- **Without `OMP_NUM_THREADS=1`,** four processes on `ubuntu-latest` did
  233 tasks per minute instead of 2365, because each one also started
  four threads for matrix algebra.

## Connecting the runners

By address, runners cannot reach each other: 0 of 54 attempts succeeded,
through private or public addresses. A tunnel is needed. These three
need no account:

- **Cloudflare quick tunnel:** all traffic goes through Cloudflare’s
  network.
- **tailcat,** a small program by Tailscale, and **iroh,** used through
  its program dumbpipe: both try to open a direct path between the
  runners, and fall back to a shared server.

| Tunnel | MB/s to a worker | MB/s back | Pairs without usable speed | Round trip, ms (range) | Ten minutes without traffic | Runner vanishes |
|:---|---:|---:|---:|---:|:---|:---|
| Cloudflare | 60 | 58 | 0 of 23 | 49 (10–83) | survives | not noticed in 10 minutes |
| tailcat | 35 | 64 | 5 of 21 | 34 (2–84) | survives | not noticed in 10 minutes |
| iroh | 7 | 48 | 3 of 7 | 24 (10–113) | survives | noticed after 31 s |

Median over pairs of runners, for pieces of 20 MB. Without usable speed
means under 3 MB/s, or not finished in 40 seconds. Sources:
`results/network.csv`, `results/silence.csv`, 25 December 2026.

- **Cloudflare is the best of the three.** tailcat is about as fast when
  it gets a direct path, with shorter round trips, but in some pairs it
  did not get one. iroh failed to move data in 3 of 7 pairs.
- **None of them promises anything.** Cloudflare says that its quick
  tunnels are [for testing and
  development](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/do-more-with-tunnels/trycloudflare/).
  The shared servers of
  [iroh](https://docs.iroh.computer/iroh-services/relays/public) and
  [tailcat](https://github.com/tailscale/tailcat#readme) limit how much
  they pass on.
- **Too many new tunnels are refused.** After about 15 tunnels in 15
  minutes from my own computer, Cloudflare answered with status 429. I
  saw this by hand; there is no log of it.

## Security

- **Traffic can be encrypted from end to end.** crew.cluster does this
  by default, and mirai does with a `tls+tcp://` address. Cloudflare
  then sees only encrypted data.
- **Encryption does not keep strangers out.** In a [test on one
  computer](experiments/local_checks.R), someone who knew only the
  address fetched the certificate from the pool itself, joined, and was
  given a task. Such a worker sees your data and code, and the main
  runner reads whatever R object it sends back.
- **On demand, the address is an input of the worker workflow,** and it
  was masked in all logs that I searched.
- **The fixed pool is not safe in a public repository yet.** The test
  passed the address in an artifact, which anyone can download, and
  without encryption. The address must be encrypted with a repository
  secret first.
- **For confidential data, use a network with accounts, such as
  Tailscale.** It needs a secret in each repository.

## Keeping results between runs

This also works without extra runners. I compared the whole `_targets`
folder as one entry in the Actions cache, the folder as an artifact, and
a content-addressed store with one cache entry per target
(`tar_repository_cas()` with [our
functions](R/tar_repository_actions_cache.R)). In the mixed set, a
fourth way keeps small targets in the folder and large ones in the
content-addressed store.

| Results | Kept as | First run | Nothing changed | Last step changed | First step changed |
|:---|:---|---:|---:|---:|---:|
| 20 of 25 MB | Folder in the cache | 8.1 | 5.7 | 7.8 | 8.5 |
| 20 of 25 MB | Folder as artifact | 8.4 | 10.9 | 21.6 | 14.0 |
| 20 of 25 MB | One entry per target | 71.0–84.7 | 3.0–3.5 | 3.6–4.8 | 12.2–38.5 |
| 300 of 10 kB and 10 of 25 MB | Folder in the cache | 5.7 | 4.5 | 8.5 | 7.7 |
| 300 of 10 kB and 10 of 25 MB | Large targets one by one | 13.8–49.8 | 4.0–4.2 | 2.7–6.7 | 9.3–24.0 |
| 500 of 10 kB and 1 of 25 MB | Folder in the cache | 4.3 | 3.9 | 3.6 | 7.6 |
| 500 of 10 kB and 1 of 25 MB | Folder as artifact | 5.1 | 5.0 | 6.1 | 6.5 |
| 500 of 10 kB and 1 of 25 MB | One entry per target | 171.5 | 5.3 | 4.8 | 189.8 |

Seconds to restore the store, run the pipeline and save the store, on
`ubuntu-latest`. The targets themselves take almost no time. Ranges are
from two runs, between which the upload code changed. The last column
changes one small and one large result. Source: `results/keep.csv`, 25
December 2026.

- **Keep the folder as one cache entry.** With up to 501 MB it took at
  most 9 seconds, and it needs only `actions/cache`.
- **One entry per target pays only for large results of which few
  change.** Each result is uploaded by itself, and read back by itself
  when a later target needs it. That is slow for many results, and in
  regions far from GitHub’s storage: 20 MB came down in 0.2 seconds in
  us-east-1, and in 1.1 in westus3.
- **It can also use up the upload quota.** GitHub allows [200 uploads
  per
  minute](https://docs.github.com/en/actions/reference/limits#existing-system-limits)
  in a repository. Sometimes 320 went through in 23 seconds. At other
  times GitHub refused, and then other jobs of the repository could not
  save their caches either.
- **Entries expire, and belong to a branch.** GitHub deletes those
  unused for 7 days and keeps 10 GB per repository by default, so a
  weekly pipeline can lose its store. A run [sees
  only](https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching)
  the entries of its own branch and of the default branch. Artifacts
  last 90 days by default.
- **Save the store even when the run fails or is cancelled**
  (`if: always()`), and skip the save when nothing changed.
- **A laptop and GitHub can use different stores,** chosen by an
  environment variable, because each keeps its own record of what is up
  to date. To share one record, both need the same definition of the
  store: when `repository` changes, targets [builds everything
  again](experiments/store_checks.R).

R and the packages need no cache of their own. With the setup found in
the other part of this repository, they were ready a few seconds after
the job started.

## Moving results during a run

Results can take two ways to the next target. Through the tunnel, they
arrive at the main runner while the other tasks still run. With the
content-addressed store, workers upload them, and the next target reads
them back. With 48 results of 10 MB, the target that needed all of them
started 4 seconds after the last was done with the tunnel, and 25
seconds after with the store. The tunnel is the better choice at this
size, and the simpler one.

For large data, these options remain:

- **Input files that all workers read:** save them once as a cache entry
  or artifact and restore them on each runner.
- **Tables:** keep them as Parquet and let DuckDB read [only the parts
  it needs](https://duckdb.org/docs/2.0/core_extensions/httpfs/https)
  over HTTP.
- **Large targets that change rarely:** the content-addressed store. An
  entry of 200 MB took 2–29 seconds to upload and 2–7 to download,
  depending on the region.
- **The main runner’s disk as a network disk:** not tested, and I do not
  recommend it. Every file operation would wait for the tunnel’s round
  trip, and all workers would depend on it.
- **An S3 bucket such as Cloudflare R2:** put off, as you asked. It
  would add durability, more space, and access from a laptop.

## When something breaks

| What happened | Result |
|----|----|
| Extra runners were cancelled | With crew, their tasks ran again elsewhere and new runners started. All 97 tasks finished in 2:56 minutes |
| The same with the plain mirai script | The script sent the lost tasks again, but no new runners started. The main runner finished alone, in 4:47 minutes |
| The whole run was cancelled | The store was saved, and the extra runners stopped 4 seconds after the main one. The next run did only the other 49 tasks |
| The pipeline step reached its time limit | The store was saved, and the next run did the other 49 tasks |
| The next run started before the store was saved | It found no store and did all 97 tasks again. A `concurrency` group in the workflow prevents this |
| The upload quota was used up by another test | The store of [two](https://github.com/noamross/rcloud/actions/runs/51848897382) [runs](https://github.com/noamross/rcloud/actions/runs/51849746323) was not saved, although the step stayed green. The workflow must check that the entry exists |
| A worker process was killed | Noticed after 0.01 seconds, on one computer |
| A runner vanished without closing its connections | With Cloudflare and tailcat, the main runner still waited after 10 minutes. The pipeline step needs a time limit, and the next run continues from the store |
| A new Cloudflare address [never worked](https://github.com/noamross/rcloud/actions/runs/51854191834) | The setup waited without end. It now opens another tunnel after 30 seconds, which I could test only with a fake one |
| The account already ran as many jobs as it may | The extra runners came 29–87 seconds after the request |

Failures, most of them on purpose, and what followed

## Logs and monitoring

- targets reports its progress in the main job’s log, whichever runner
  does the work.
- Logs of on-demand workers are in workflow runs of their own, named
  after the main run. A [script](experiments/summarise_run.sh) collects
  them into tables of jobs and tasks, which this page uses.
- A summary on the run’s page, with failed targets, times and links to
  the worker runs, would be a small addition. It is not built yet.

## Limits

| Limit | Value |
|----|----|
| Jobs at once, whole account | [20 (Free)](https://docs.github.com/en/actions/reference/limits#job-concurrency-limits-for-github-hosted-runners), 40 (Pro), 60 (Team) |
| Length of a job | [6 hours](https://docs.github.com/en/actions/reference/limits#existing-system-limits), 15 minutes on `ubuntu-slim` |
| Memory and disk of a runner | [16 GB](https://docs.github.com/en/actions/reference/runners/github-hosted-runners#standard-github-hosted-runners-for-public-repositories) and 14 GB; 8 GB and 14 GB in a private repository |
| Requests at once through a Cloudflare quick tunnel | [200](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/do-more-with-tunnels/trycloudflare/) |
| Most R workers tested together | 16 |

Limits that matter for a pool of runners

- GitHub’s terms allow Actions only for work [related to the
  repository’s own software
  project](https://docs.github.com/en/site-policy/github-terms/github-terms-for-additional-products-and-features#actions).
  Large computations for their own sake are a risk.
- A pipeline can start the worker workflow only if that is [on the
  default
  branch](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#workflow_dispatch)
  or has run once before.
- Pull requests from forks get [a read-only
  token](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#workflows-in-forked-repositories),
  so they cannot start runners on demand.

## Reproducibility, scalability, maintenance

- **Reproducibility.** R and package versions are the same on every
  runner. targets gives each target its own seed, so the number of
  runners does not change results; a mirai script must set a seed
  itself. Processors differ between runners, and arm and x64 can differ
  in the last digits, so keep one store per architecture. I did not
  compare results between processors.
- **Scalability.** All results pass through one main runner, so its
  memory and the tunnel set the limit for large data. For many small
  tasks it is the number of jobs: 20 give at most 80 workers. Beyond
  that, use a larger runner or a real cluster.
- **Maintenance.** The test version consists of 353 lines of shell
  scripts and workflows. It depends on a free tunnel service, and on the
  form of the job scripts that crew.cluster writes for Slurm. The store
  with one entry per target also relies on a GitHub interface that is
  not documented for this use. The plain cache folder depends on none of
  these.

## What comes next

Decided on 25 December 2026, after these findings:

- The template offers one runner with a kept store, and extra runners on
  demand. The fixed pool will not be built.
- Cloudflare’s quick tunnel is the default. Tailscale becomes an option
  for confidential data.
- The workflows, scripts and reusable action go into the `crew.gha`
  repository, the store with one entry per target into `tarchive`.
- This happens in a later session. [docs/status.md](docs/status.md) says
  what exists, what is missing, and in which cases it has to work.

The template should also do what the tests had to learn: check that the
store was saved, limit the time of the pipeline step, and never run
twice at once.

## Not tested

- Tailscale’s own network, which includes 1,000 [free minutes a
  month](https://tailscale.com/pricing) for short-lived computers, and
  ngrok, whose free plan ends at 1 [GB a
  month](https://ngrok.com/docs/pricing-limits/free-plan-limits/) and
  asks for [a payment
  card](https://ngrok.com/docs/universal-gateway/tcp). Both need
  accounts.
- S3 storage, and more than 16 workers.
- Private repositories. Their speed is estimated from half the
  processors.
