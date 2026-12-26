// Bundle R, packages and a repository for runtimes that forbid eval() and compiling Wasm, such as
// Cloudflare Workers. Writes generated/ (modules, files, wrangler imports) and prints a JSON summary.
// Usage: node build.mjs [package ...]
//        node build.mjs --repo <folder> --script <file>    adds the files and what the script uses
import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";
import { createRequire } from "node:module";
import { parseArgs } from "node:util";
import { base, packagesOf } from "./packages.mjs";

const { values: { repo, script }, positionals: asked } = parseArgs({
  allowPositionals: true, options: { repo: { type: "string" }, script: { type: "string" } },
});

globalThis.self ??= globalThis; // some packages look for `self.crypto` when they load
const out = "generated";
const dist = path.dirname(createRequire(import.meta.url).resolve("webr"));
const binaries = "https://repo.r-wasm.org/bin/emscripten/contrib/4.6";
const cache = process.env.WEBR_CACHE ?? ".cache";
fs.rmSync(out, { recursive: true, force: true });
fs.mkdirSync(`${out}/wasm`, { recursive: true });
fs.mkdirSync(cache, { recursive: true });

// 1. R.js as an ES module, with the three forbidden operations sent to hooks.
let js = fs.readFileSync(`${dist}/R.js`, "utf8");
const swap = (from, to) => {
  const parts = js.split(from);
  if (parts.length < 2) throw new Error(`R.js changed; pattern not found: ${from}`);
  js = parts.join(to);
};
swap("var Module = globalThis.Module;", "");
swap('var Module=typeof Module!="undefined"?Module:{};', "");
swap("ENVIRONMENT_IS_WEB=!!globalThis.window", "ENVIRONMENT_IS_WEB=false");
swap("ENVIRONMENT_IS_WORKER=!!globalThis.WorkerGlobalScope", "ENVIRONMENT_IS_WORKER=true");
swap('ENVIRONMENT_IS_NODE=globalThis.process?.versions?.node&&globalThis.process?.type!="renderer"',
  "ENVIRONMENT_IS_NODE=false");
swap("_scriptName=self.location.href", '_scriptName="file:///"');
swap("eval(func)", "hooks.code(func)");
swap("function loadLibData(){", `function loadLibData(){
  const ready=hooks.library(libName,()=>{const f=findLibraryFS(libName,flags.rpath);
    return f?FS.readFile(f,{encoding:"binary"}):null});
  if(ready)return flags.loadAsync?Promise.resolve(ready):ready;`);
swap("var convertJsFunctionToWasm=(func,sig)=>{",
  "var convertJsFunctionToWasm=(func,sig)=>{return hooks.wrap(func,sig);");
js = js.replace(/([^A-Za-z_.])eval\(/g, "$1hooks.forbidden(");
fs.writeFileSync(`${out}/R.mjs`, `export default function (Module, hooks) {\n${js}\n}\n`);
fs.copyFileSync(`${dist}/R.wasm`, `${out}/wasm/R.wasm`);

// 2. Packages and their dependencies, without help pages and docs.
const get = async (name) => {
  const file = `${cache}/${name}`;
  if (!fs.existsSync(file)) {
    const res = await fetch(`${binaries}/${name}`);
    if (!res.ok) throw new Error(`${res.status} for ${name}`);
    fs.writeFileSync(file, Buffer.from(await res.arrayBuffer()));
  }
  return fs.readFileSync(file);
};
const packages = new Map();
if (asked.length || repo) {
  const records = new Map((await get("PACKAGES")).toString().split(/\n\n+/).map((block) => {
    const f = Object.fromEntries(block.replace(/\n\s+/g, " ").split("\n").map((l) => {
      const i = l.indexOf(":");
      return [l.slice(0, i), l.slice(i + 1).trim()];
    }));
    return [f.Package, f];
  }));
  const add = (name) => {
    if (base.has(name) || packages.has(name)) return;
    const r = records.get(name);
    if (!r) throw new Error(`No Wasm binary for ${name}`);
    packages.set(name, r);
    `${r.Depends ?? ""},${r.Imports ?? ""}`.split(",").map((d) => d.replace(/\(.*/, "").trim())
      .filter(Boolean).forEach(add);
  };
  asked.forEach(add);
  // A package that the script names but webR lacks is left to fail when the script needs it.
  if (repo) packagesOf(repo, script).filter((name) => records.has(name)).forEach(add);
}
const files = [];
if (repo) {
  for (const entry of fs.readdirSync(repo, { recursive: true, withFileTypes: true })) {
    if (!entry.isFile()) continue;
    const file = path.join(entry.parentPath, entry.name);
    files.push([`/repo/${path.relative(repo, file)}`, fs.readFileSync(file)]);
  }
}
// webR loads these images on demand. pdf() needs the encodings and font metrics, and the
// geospatial packages need the databases of PROJ, GDAL and UDUNITS.
const has = (...names) => names.some((name) => packages.has(name));
const images = ["lib/R/library/grDevices/enc", "lib/R/library/grDevices/afm", "lib/R/library/parallel"];
if (has("sf", "terra", "lwgeom")) images.push("share/proj", "share/gdal");
if (has("units")) images.push("share/udunits");
for (const part of images) {
  const image = `${dist}/vfs/usr/${part}`;
  const data = zlib.gunzipSync(fs.readFileSync(`${image}.data.gz`));
  for (const f of JSON.parse(fs.readFileSync(`${image}.js.metadata`)).files) {
    files.push([`/usr/${part}${f.filename}`, data.subarray(f.start, f.end)]);
  }
}
const skip = /^[^/]+\/(help|html|doc|demo|tests|include|po|man|examples|tinytest|testthat)\//;
await Promise.all([...packages.values()].map(async (r) => {
  const tar = zlib.gunzipSync(await get(r.File));
  let long = null;
  for (let i = 0; i + 512 <= tar.length && tar[i] !== 0;) {
    const text = (a, b) => tar.subarray(i + a, i + b).toString().replace(/\0.*$/s, "");
    const size = parseInt(text(124, 136).trim(), 8), type = String.fromCharCode(tar[i + 156]);
    const body = tar.subarray(i + 512, i + 512 + size);
    let name = long ?? [text(345, 500), text(0, 100)].filter(Boolean).join("/");
    long = null;
    if (type === "L") long = body.toString().replace(/\0.*$/s, "");
    else if (type === "x") long = /\d+ path=(.*)\n/.exec(body.toString())?.[1] ?? null;
    else if ((type === "0" || type === "\0") && name.includes("/") && !skip.test(name)) {
      files.push([`/usr/lib/R/library/${name}`, Buffer.from(body)]);
    }
    i += 512 + Math.ceil(size / 512) * 512;
  }
}));

// 3. Start R once with recording hooks to learn which libraries, snippets and signatures it needs.
const libraries = new Map();
const keepLibrary = (file, bytes) => {
  const name = `${file.replace(/^\//, "").replace(/^usr\/lib\/R\/(library\/)?/, "").replace(/[/.]/g, "_")}.wasm`;
  fs.writeFileSync(`${out}/wasm/${name}`, bytes);
  libraries.set(file, name);
  return new WebAssembly.Module(bytes);
};
const packed = [];
let offset = 0;
const index = files.map(([name, body]) => {
  if (name.endsWith(".so")) {
    keepLibrary(name, body);
    body = Buffer.from("precompiled");
  }
  packed.push(body);
  offset += body.length;
  return [name, offset - body.length, offset];
});
const data = Buffer.concat(packed);
fs.writeFileSync(`${out}/files.bin`, data);
fs.writeFileSync(`${out}/files.json`, JSON.stringify(index));

const snippets = new Set(), signatures = new Set();
const wrapper = (sig) => {
  const code = { i: 127, p: 127, j: 126, f: 125, d: 124, e: 111 };
  const types = (s) => [s.length, ...[...s].map((c) => code[c])];
  const type = [1, 96, ...types(sig.slice(1)), ...types(sig[0] === "v" ? "" : sig[0])];
  return Uint8Array.of(0, 97, 115, 109, 1, 0, 0, 0, 1, type.length, ...type,
    2, 7, 1, 1, 101, 1, 102, 0, 0, 7, 5, 1, 1, 102, 0, 0);
};
const { createR } = await import("./host.mjs");
const R = await createR({
  wasm: new WebAssembly.Module(fs.readFileSync(`${out}/wasm/R.wasm`)),
  library: (file) => libraries.has(file) ?
    new WebAssembly.Module(fs.readFileSync(`${out}/wasm/${libraries.get(file)}`)) : undefined,
  code: new Map(), wrappers: new Map(), files: { index, data },
}, {
  onLibrary: (file, read) => keepLibrary(file, read() ?? fs.readFileSync(`${dist}/${file}`)),
  onCode: (source) => (snippets.add(source), (0, eval)(source)),
  onSignature: (sig) => (signatures.add(sig), new WebAssembly.Module(wrapper(sig))),
});
const load = ["stats", "graphics", "grDevices", "utils", "methods", "tools", "parallel", "grid",
  "splines", ...packages.keys()];
for (const p of load) {
  const said = R.eval(`suppressWarnings(suppressMessages(loadNamespace("${p}"))); invisible()`);
  if (said) console.log(`${p}: ${said}`);
}
// A few calls that load R's own modules on first use.
R.eval('solve(matrix(c(2, 0, 0, 2), 2)); capabilities()');
const version = R.eval("cat(R.version.string)"); // before the script, which may quit R
if (repo) {
  try {
    console.error(`${script} while building:\n${R.eval(`setwd("/repo"); source("${script}")`)}`);
  } catch (e) {
    if (e?.status !== 0) throw e; // q() ends R with its exit status
  }
}

for (const sig of signatures) fs.writeFileSync(`${out}/wasm/sig_${sig}.wasm`, wrapper(sig));
const id = (s) => s.replace(/[^A-Za-z0-9]/g, "_");
fs.writeFileSync(`${out}/code.mjs`, `export default new Map([${
  [...snippets].map((s) => `[${JSON.stringify(s)}, ${s.replace(/;\s*$/, "")}]`).join(",\n")}]);\n`);
fs.writeFileSync(`${out}/manifest.json`, JSON.stringify({
  libraries: [...libraries], signatures: [...signatures],
}));
fs.writeFileSync(`${out}/kit.mjs`, [
  'import wasm from "./wasm/R.wasm";',
  ...[...libraries.values()].map((f) => `import lib_${id(f)} from "./wasm/${f}";`),
  ...[...signatures].map((s) => `import sig_${s} from "./wasm/sig_${s}.wasm";`),
  'import data from "./files.bin";',
  'import index from "./files.json";',
  'import code from "./code.mjs";',
  `const libraries = new Map([${[...libraries].map(([p, f]) => `[${JSON.stringify(p)}, lib_${id(f)}]`)}]);`,
  `const wrappers = new Map([${[...signatures].map((s) => `["${s}", sig_${s}]`)}]);`,
  "export default { wasm, library: (path) => libraries.get(path), wrappers, code,",
  "  files: { index, data: new Uint8Array(data) } };",
].join("\n"));

const size = (f) => fs.statSync(`${out}/${f}`).size;
const mb = (n) => (n / 2 ** 20).toFixed(1);
const wasms = fs.readdirSync(`${out}/wasm`).reduce((a, f) => a + size(`wasm/${f}`), 0);
console.log(JSON.stringify({
  packages: packages.size, libraries: libraries.size, snippets: snippets.size,
  signatures: [...signatures], bundle_mib: mb(wasms + data.length + size("R.mjs") + size("files.json")),
  wasm_mib: mb(wasms), files_mib: mb(data.length), r_memory_mib: mb(R.memory()),
  r_version: version,
}));
