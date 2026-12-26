# webr-function: one R function as a web endpoint, with webR
## Run
- `npm ci`, `npm run build`, `npm start` or `npm run dev`
- `npm test` before you finish

## Files
| File | What |
|---|---|
| `R/` | the function |
| `example.R` | one call of it, run by the build |
| `handler.mjs` | parameter checks, R start, answer |
| `worker.mjs`, `server.mjs` | Cloudflare Worker; Node and Deno |
| `build.sh` | copies `R/` and `example.R` and runs `webr/build.mjs` on the copy |
| `webr/` | build and host code. Do not edit; `webr/generated/` is output |

## Change it
- Request values reach R only through `/tmp/request.json`, never inside R code.
- Keep R's error text out of answers. It is in the server's log.
- A new package or code path must be reached by `example.R`.
- Do not deploy unless asked.
