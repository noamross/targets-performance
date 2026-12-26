// Example of a Worker that offers one R function: GET /?species=Gentoo
// Build with: node build.mjs --repo ../../bench/install/script_example --script answer.R
// Try with:   npx wrangler dev function.mjs
import { createR } from "./host.mjs";
import kit from "./generated/kit.mjs";

let ready;

export default {
  async fetch(request) {
    const species = new URL(request.url).searchParams.get("species");
    if (!["Adelie", "Gentoo", "Chinstrap"].includes(species)) {
      return new Response("Unknown species\n", { status: 400 });
    }
    ready ??= createR(kit).catch((error) => {
      ready = undefined; // so that the next request tries again
      throw error;
    });
    const R = await ready;
    const json = R.eval(
      `source("/repo/R/slope.R"); cat(jsonlite::toJSON(slope("${species}"), auto_unbox = TRUE))`,
    );
    if (json.startsWith("ERROR:")) return new Response("R failed\n", { status: 500 });
    return new Response(json, { headers: { "content-type": "application/json" } });
  },
};
