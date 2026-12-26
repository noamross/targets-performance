// Find the packages that an R script and the files in R/ use: library(x), requireNamespace("x"), x::y.
// $WASM_PACKAGES adds the ones that code names in another way, such as tar_option_set(packages = "x").
import fs from "node:fs";
import path from "node:path";

export const base = new Set(("R base compiler datasets graphics grDevices grid methods parallel splines " +
  "stats stats4 tcltk tools utils webr").split(" "));

const calls = /\b(?:library|require|requireNamespace|loadNamespace)\(\s*["']?([A-Za-z][\w.]+)|\b([A-Za-z][\w.]+):::?[\w.`]/g;

export function packagesOf(repo, script) {
  const dir = path.join(repo, "R");
  const more = fs.existsSync(dir) ? fs.readdirSync(dir).filter((f) => /\.[Rr]$/.test(f)) : [];
  const files = [path.join(repo, script), ...more.map((f) => path.join(dir, f))];
  const code = files.map((f) => fs.readFileSync(f, "utf8").replace(/^\s*#.*$/gm, "")).join("\n");
  const named = (process.env.WASM_PACKAGES ?? "").split(/\s+/).filter(Boolean);
  const found = [...code.matchAll(calls)].map((match) => match[1] ?? match[2]);
  return [...new Set([...named, ...found])].filter((name) => !base.has(name));
}
