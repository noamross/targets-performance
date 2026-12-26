# r-anywhere

An R workflow that runs the same way on your computer, on GitHub Actions, in Claude and Copilot
cloud sessions, and in a container.

| Where | How |
|---|---|
| Your computer | [Install rig](https://github.com/r-lib/rig#installation) and [Quarto](https://quarto.org/docs/get-started/), then `rig run make` |
| GitHub Actions | `.github/workflows/run.yml` runs `bash setup.sh` and `rig run make` |
| Claude in the cloud | Allow the hosts below. `.claude/settings.json` runs `setup.sh` at the start of a session. |
| Copilot in the cloud | `.github/workflows/copilot-setup-steps.yml` runs `setup.sh`, once it is on the default branch |
| Copilot cloud sandbox | Allow the hosts below. `.github/hooks/setup.json` runs `setup.sh`. |
| Container | `docker build -t r-anywhere . && docker run --rm r-anywhere` |

## Hosts to allow
| Agent | Where to add them |
|---|---|
| Claude | Edit the environment. Network access: Limited. Add to Allowed domains, and keep Allow package managers checked. |
| Copilot | Repository Settings, Copilot, Internet access, custom allowlist |

To run the workflow:

    p3m.dev
    cdn.posit.co
    api.r-hub.io
    rspm-sync.rstudio.com

For `rig proj add` and `setup.sh dev` as well:

    ppm.r-pkg.org
    ppm-bioc.r-pkg.org

## Files
| File | What |
|---|---|
| `rproj.toml`, `rproj.lock` | the packages you chose and the name of the script to run, and exact versions of everything |
| `setup.sh` | installs rig, Quarto, R and the packages on a machine without them. Delete its lines for Quarto if you have no Quarto documents. |
| `AGENTS.md` | what an agent cannot find out by itself |
