# r-anywhere-app

R over HTTP from one container, as a plumber API or as a Shiny app. Both fit a slope on
`datasets::penguins`, and hand slow work to mirai so that other requests are still answered.

| Where | How |
|---|---|
| Your computer | [Install rig](https://github.com/r-lib/rig#installation), then `rig run api` or `rig run app`, and open <http://localhost:8080> |
| Any container host | `docker build -t r-anywhere-app .`, then `docker run --rm -p 8080:8080 -e SERVE=api r-anywhere-app` |
| Google Cloud Run | `gcloud run deploy r-anywhere-app --source . --region us-central1 --memory 512Mi --max-instances 1 --allow-unauthenticated --set-env-vars SERVE=api` |
| Cloudflare Containers | `cd cloudflare && npm ci && npx wrangler deploy` (needs Docker and a paid Workers plan) |

`SERVE` is `api` or `app`. On Cloudflare, set it in `cloudflare/wrangler.jsonc`.

## Agents in the cloud
`.claude/settings.json`, `.github/hooks/setup.json` and `.github/workflows/copilot-setup-steps.yml`
(once on the default branch) run `setup.sh` for Claude and Copilot. Where the agent limits the
network, allow `p3m.dev`, `cdn.posit.co`, `api.r-hub.io` and `rspm-sync.rstudio.com`, and for
`rig proj add` and `setup.sh dev` also `ppm.r-pkg.org` and `ppm-bioc.r-pkg.org`. These files were
not tried with this template.

## The API
| Route | Answer |
|---|---|
| `/ping` | `{"ok":true}` |
| `/slope?species=Gentoo` | the slope, or status 400 for an unknown species |
| `/slow?species=Gentoo` | the same after three seconds, from a mirai worker |

## Settings
| Variable | Default | What |
|---|---|---|
| `SERVE` | `api` | what to serve |
| `PORT` | `8080` | Cloud Run sets it |
| `WORKERS` | `2` | mirai workers, each one more R process |

On Cloud Run, for the app, add `--session-affinity --timeout 3600`: a session is one long
WebSocket connection. `--allow-unauthenticated` lets anyone call the service.

`--max-instances 1` and the single Cloudflare container keep a Shiny session with its R. An API
can run more.

## Memory
In local Docker on arm64, 256 MiB was enough with two workers, with little to spare. 192 MiB was
not: the container was killed for lack of memory. With `WORKERS=1`, 192 MiB was enough for a few
requests. Cloudflare's `basic` (1 GiB) and the 512 MiB above leave room for your own packages.

## What was tested
- `bash test.sh`: the image in local Docker on arm64.
- `npx wrangler dev` (API and app, with the Shiny WebSocket) on arm64. It answers gzip to a
  client that did not ask for it, so use `curl --compressed`. To test the app there, run
  `npx wrangler dev --var SERVE:app`.
- Not tested: a real Cloud Run or Cloudflare account, and the image on x86-64.

## Files
| File | What |
|---|---|
| `R/functions.R` | the calculation |
| `api.R`, `app.R` | the plumber routes and the Shiny app |
| `serve.R`, `bin/` | start one of them; `bin/` gives `rig run` its two names |
| `rproj.toml`, `rproj.lock` | the packages you chose, and exact versions of everything |
| `setup.sh` | installs rig, R and the packages on Linux; the Dockerfile and the agents use it |
| `Dockerfile` | R, packages and code, run by an ordinary user |
| `cloudflare/` | the Worker in front of the container |
| `test.sh` | builds the image and checks both servers |
| `AGENTS.md` | what an agent cannot find out by itself |
