# mypackage

An R package that is checked quickly on GitHub, and that Claude and Copilot can work on in the cloud.

| Where | How |
|---|---|
| Your computer | [Install rig](https://github.com/r-lib/rig#installation), then `rig pkg install --dev --no-install-self . devtools` and `rig run -e 'devtools::test()'` |
| GitHub Actions | `.github/workflows/check.yml` runs `R CMD check`, see below |
| Claude in the cloud | Allow the hosts below. `.claude/settings.json` runs `setup.sh` at the start of a session. |
| Copilot in the cloud | `.github/workflows/copilot-setup-steps.yml` runs `setup.sh`, once it is on the default branch |
| Copilot cloud sandbox | Allow the hosts below. `.github/hooks/setup.json` runs `setup.sh`. |

## Checks
| When | Where |
|---|---|
| Push | Linux with the current R |
| Pull request that is ready for review | also macOS, Windows, R-devel and the previous R |

A draft pull request does not start the second row. The
[options](https://github.com/noamross/r-cloud-pipelines/blob/main/.github/workflows/r-check.yml) of
the check go under `with:` in `check.yml`.

## Hosts to allow
| Agent | Where to add them |
|---|---|
| Claude | Edit the environment. Network access: Limited. Add to Allowed domains, and keep Allow package managers checked. |
| Copilot | Repository Settings, Copilot, Internet access, custom allowlist |

    p3m.dev
    cdn.posit.co
    api.r-hub.io
    rspm-sync.rstudio.com
    ppm.r-pkg.org
    ppm-bioc.r-pkg.org

## Make it yours
Change the name in `DESCRIPTION`, `LICENSE`, `tests/testthat.R`, `AGENTS.md` and this file, then
replace `R/slopes.R` and its test.
