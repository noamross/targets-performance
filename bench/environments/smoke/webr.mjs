// Run one probe of capabilities.R in webR on Node. Without a name, list the probes.
// Usage: node webr.mjs | xargs -P 4 -n 1 node webr.mjs     prints the CAP| lines
// One process each: webR's downloads in one process overwrite each other.
import fs from "node:fs";
import { Session } from "../../wasm/webr/session.mjs";

const near = (path) => fs.readFileSync(new URL(path, import.meta.url));
const R = new Session({
  known: [...near("../../install/sets/matrix.txt").toString().split("\n"), "arrow", "polars"].filter(Boolean),
  setup: near("capabilities.R").toString().replace(/\nrequested <- [\s\S]*$/, ""), // only the definitions
  limit: 90,
});
const [name] = process.argv.slice(2);
if (name) {
  console.log(await R.run(`run_probe("${name}")`)
    .catch((error) => `CAP|${name}|fail||${String(error.message).replace(/[|\s]+/g, " ").slice(0, 200)}`));
} else {
  await R.start();
  console.log((await R.webR.evalRRaw("names(probes)", "string[]")).join("\n"));
}
process.exit(0);
