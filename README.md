# r-cloud-pipelines

R [{targets}](https://docs.ropensci.org/targets/) pipelines that run fast, on your own computer and on machines that start empty and disappear after minutes: GitHub runners, the cloud machines of Claude and Copilot, containers, and JavaScript runtimes.

| You want to | Use |
|---|---|
| speed up a slow pipeline | the agent skill [`targets-performance`](#the-skill), or its [guides](https://noamross.github.io/r-cloud-pipelines/), which need no agent |
| run a pipeline on GitHub, in an agent's cloud session or in a container | the files in [`templates/pipeline/`](templates/pipeline/) |
| see whether your repository works in those places | the reusable workflow [`r-env-check.yml`](#try-a-repository-in-other-environments) |
| spread one pipeline over several GitHub runners, or keep its results between runs | the [findings](bench/runners/findings.md). A package for each is planned |

The advice rests on the measurements and the cited sources in this repository.

## Install

```sh
claude plugin install r-cloud-pipelines --marketplace noamross/r-cloud-pipelines
# other agents: copy or symlink skills/targets-performance into the agent's skills directory
```

## The skill

In a {targets} project, ask the agent to speed up the pipeline, or invoke the skill `targets-performance`.

It profiles a pipeline's store, build graph and machine with shipped read-only scripts, predicts what each change will buy, and proposes strategies ranked by gain, exactness and risk: fast replacement functions, vectorization and string tricks, model fitting, operation order, storage formats, one big table that many targets read, memory settings, branching and batching, crew parallelism without thread oversubscription, quicker rebuilds after small edits, stores shared by several versions of the code, remote parquet with duckdb, downloads, BLAS and worker start-up. Every recommendation carries a measured speedup and its output-identity risk, and the user picks what to implement.

- `SKILL.md`: the method, guardrails, and a symptom → strategy → reference table.
- `references/`: one topic per page, loaded on demand. Numbers are generated from the benchmark results.
- `scripts/`: `check_versions.R`, `machine_profile.R`, `tar_profile.R`, `tar_dag.R`, `tar_partial.R` (what each reader of a big target uses), `tar_blast.R` (what an edit reruns), `startup_cost.R`, `tar_snapshot.R`, `formats.R`, and `profile_pipeline.R` + `profile_summary.R`. Only `profile_pipeline.R` runs the commands of targets, and only after `run=TRUE`; those that need the graph evaluate `_targets.R`, as every `tar_*()` function does.

The scripts also run by hand from the root of a project:

```sh
Rscript path/to/skills/targets-performance/scripts/tar_profile.R   # store and script come from the project's settings
```

## Try a repository in other environments

This workflow runs your setup and your pipeline in the environments that you name. GitHub's runners are real, the others are imitated with their published limits and network rules.

```yaml
# .github/workflows/environments.yml
on: workflow_dispatch
jobs:
  environments:
    uses: noamross/r-cloud-pipelines/.github/workflows/r-env-check.yml@main
    with:
      environments: github claude-r copilot-r lambda   # all names: check/environments.json
      required: github claude-r                        # the workflow fails if one of these does
      setup: bash setup.sh
      run: rig run make
```

## In this repository

| Path | What |
|---|---|
| `skills/`, `references/` | the skill, and the Quarto sources of its reference pages |
| `templates/`, `check/` | setups to copy, and the imitated environments |
| `bench/` | all benchmarks and measurements, by topic, with their results |
| `bench/site/`, `site/` | the sources of the website, and of one about cloud machines that is not published yet |
| `data/sources/` | facts and published values, with URL, date and quotation |
| `docs/` | decisions, architecture, plan, status |

`AGENTS.md` says how to run things.

## License

MIT.
