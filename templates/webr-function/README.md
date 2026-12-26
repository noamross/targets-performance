# One R function as a web endpoint
[webR](https://docs.r-wasm.org/webr/latest/) is R compiled to WebAssembly. Here it runs one R
function in a Cloudflare Worker, Node or Deno. There is no R to install and no container.

The function fits body mass on flipper length for one penguin species:

    GET /?species=Gentoo&label=any+text
    {"species":"Gentoo","n":123,"grams_per_mm":54.6,"label":"any text"}

`species` is `Adelie`, `Gentoo` or `Chinstrap`. `label` is free text of up to 100 characters,
returned as sent.

## Use it
    npm ci
    npm run build
    npm start          # Node, on port 8000 or $PORT
    # npm run dev      # Worker on your computer (wrangler dev)
    # npm test         # builds, then checks the answers in Node and wrangler dev

The build needs bash, Node 22 or later, and network access to `repo.r-wasm.org`.
Build again after a change to `R/`.

| Where | How |
|---|---|
| Cloudflare Worker | `npm run deploy` (needs `npx wrangler login` once, and a paid plan) |
| Node | `npm run build`, then `npm start` |
| Deno | `npm ci && npm run build`, then `deno run -A --node-modules-dir=manual --v8-flags=--liftoff-only,--no-wasm-tier-up,--no-wasm-dynamic-tiering server.mjs` |

No real Cloudflare account was used to test this. The Worker ran only in `wrangler dev`, which
does not enforce the memory or CPU limits.

## Change it
- **Function:** edit or add files in `R/`. All of them are loaded when R starts.
- **Parameters:** `handler.mjs` checks them, and `answer()` reads them from a JSON file. Change
  both. Never paste request text into R code.
- **Example:** `example.R` must call your function with every package it needs. The build runs it
  to record what R loads. What it does not reach can fail later, in the Worker only.
- **Packages:** write `pkg::fun()` or `library(pkg)` in `R/`, and build. A package named in
  another way goes into `WASM_PACKAGES="a b" npm run build`.
- **Tests:** put your expected answers into `test.mjs`.

## Limits
- **Packages:** only those that [repo.r-wasm.org](https://repo.r-wasm.org/) has as WebAssembly.
  arrow and qs2 are not there. The build takes the current version: `rproj.lock` and the like
  play no part. It keeps downloads in `webr/.cache/`; delete that folder to update.
- **R:** no other processes, no threads, no ports. In the Worker, R has no network.
- **Size:** this example is 23.5 MiB as counted by the build, and `wrangler deploy --dry-run`
  reports an upload of 24302 KiB (14811 KiB gzip). A Worker may have
  [64 MiB](https://developers.cloudflare.com/workers/platform/limits/#worker-size).
- **Worker memory:** the limit is
  [128 MB](https://developers.cloudflare.com/workers/platform/limits/#memory). A bundle with
  jsonlite used 55.4 MiB for R and 31.2 to 31.9 MiB for JavaScript on the local platform
  (`bench/wasm/results/workers.csv` in the template's source repository, set `jsonlite`).
- **Node and Deno memory:** the server held about 220 MB (Node 22) and 290 MB (Deno 2.9) after
  two requests, on an Apple silicon Mac.
- **CPU time:** the free Workers plan allows
  [10 ms per request](https://developers.cloudflare.com/workers/platform/limits/#cpu-time),
  too little to start R.

The first request starts R. On the same Mac it took about 0.5 s in Node, 0.8 s in Deno and 1.1 s
in `wrangler dev`. Later requests took under 40 ms.
