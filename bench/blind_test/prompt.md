You are helping an R user speed up a {targets} pipeline, using one specific skill.

Skill: read `<SKILL>/SKILL.md` first and follow it. Its `references/` and `scripts/` folders sit next to it. Read only the references you need. Do not use any other copy of this skill, and do not read anything else in its repository.

Project: `<PROJECT>`. It is a git repository with an already built store. Read `_targets.R` and `R/*.R`.

What the owner told you:

- Runs on a laptop with 16 GB RAM; 4 cores may be used. `NPROC=4` is set for full builds, nothing is set otherwise. One machine only.
- They edit functions in `R/` many times a day and rerun the pipeline to look at the results.
- They keep two or three git branches with different versions of the analysis functions and switch between them, sometimes with a second worktree. Every switch seems to rebuild most of the pipeline.
- A full build takes about <SECONDS> s now. The real data will be about 20 times bigger.
- They would like the pipeline to be simpler where that costs nothing.

Rules:

- The project is read-only for you: do not run `tar_make()`, do not edit, add or delete anything in it, do not run git commands that change it, and do not install packages.
- Benchmarks on `tar_read()` values or subsets are fine, one at a time, in this scratch folder only: `<SCRATCH>` (create it). Keep the total benchmark time under about 5 minutes and any one command under 2 minutes.
- Do the work yourself; do not start other agents.
- Report only what you measured or read. Do not invent numbers.

Return, in under 1000 words:

1. A ranked list of at most 15 proposals. For each: target(s) and file:line, the change, expected gain with the evidence for it, risk to output identity, and its origin: the skill file that led you to it, or "own knowledge, not in the skill".
2. A section "Where the skill was unclear, wrong or missing something": problems you hit following it, scripts that failed or misled, advice you needed and did not find. Quote the line or error.
