// Time R in the current JavaScript runtime. Works in Node, Deno and Bun.
// Usage: try.mjs <kit|npm> <set>     sets: sets.json
// Prints EDGE|runtime|version|way|set|start_s|first_call_s|warm_ms|rss_mb|result
import fs from "node:fs";

const [way, set] = process.argv.slice(2);
const here = new URL(".", import.meta.url);
const { packages, code, expect } =
  JSON.parse(fs.readFileSync(new URL("sets.json", here)))[set];
const [runtime, version] = globalThis.Deno ? ["deno", Deno.version.deno] :
  globalThis.Bun ? ["bun", Bun.version] : ["node", process.versions.node];
const now = () => performance.now();
const say = (...x) => console.log(["EDGE", runtime, version, way, set, ...x].join("|"));

let evalR;
const t0 = now();
try {
  if (way === "kit") {
    const { startR, saveMemory } = await import("../../../check/wasm/kit.mjs");
    if (process.env.SAVE_MEMORY) saveMemory();
    const dir = new URL("../../../check/wasm/generated/", here);
    const R = await startR((name) => fs.promises.readFile(new URL(name, dir)));
    evalR = async (text) => R.eval(text);
  } else {
    const { WebR } = await import("webr");
    const webR = new WebR({ interactive: false });
    await webR.init();
    if (packages.length) await webR.installPackages(packages, { quiet: true });
    evalR = (text) => webR.evalRString(`paste(utils::capture.output({ ${text} }), collapse = "\\n")`);
  }
  const t1 = now();
  const quiet = `suppressPackageStartupMessages({ ${code} })`;
  const got = await evalR(quiet);
  const t2 = now();
  await evalR(quiet);
  const t3 = now();
  say(((t1 - t0) / 1000).toFixed(2), ((t2 - t1) / 1000).toFixed(2), (t3 - t2).toFixed(1),
    Math.round(process.memoryUsage().rss / 1e6), got.trim() === expect ? "ok" : `got ${got.slice(0, 80)}`);
} catch (e) {
  say("", "", "", "", `fail: ${String(e?.message ?? e).split("\n")[0].slice(0, 160)}`);
}
process.exit(0);
