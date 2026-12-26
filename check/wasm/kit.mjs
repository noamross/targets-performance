// Runs R in this thread from the files that build.mjs writes, in any JavaScript
// runtime that can compile Wasm from bytes: Node, Deno, Bun, Supabase Edge Functions.
import { createR } from "./host.mjs";
import code from "./generated/code.mjs";

// V8's optimising Wasm compiler needs over 1 GB for R.wasm. Its simple compiler needs under 512 MB
// and makes slower code. Call this first in Node, where a function cannot pass flags itself.
// The second and third flag follow from the first only when they are given on the command line.
export function saveMemory() {
  const v8 = globalThis.process?.getBuiltinModule?.("node:v8");
  for (const flag of ["--liftoff-only", "--no-wasm-tier-up", "--no-wasm-dynamic-tiering"]) {
    v8?.setFlagsFromString?.(flag);
  }
}

// `read(name)` returns the bytes of one generated file, from disk or over the network.
export async function startR(read) {
  const json = async (name) => JSON.parse(new TextDecoder().decode(await read(name)));
  const compile = async (name) => new WebAssembly.Module(await read(`wasm/${name}`));
  const { libraries, signatures } = await json("manifest.json");
  const all = (pairs) => Promise.all(pairs.map(async ([key, name]) => [key, await compile(name)]));
  const [wasm, library, wrappers, index, data] = await Promise.all([
    compile("R.wasm"), all(libraries), all(signatures.map((s) => [s, `sig_${s}.wasm`])),
    json("files.json"), read("files.bin"),
  ]);
  const modules = new Map(library);
  return createR({
    wasm, library: (path) => modules.get(path), wrappers: new Map(wrappers), code, files: { index, data },
  });
}
