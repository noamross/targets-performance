// R as an AWS Lambda function on the Node runtime. Vercel and Netlify Node functions run on Lambda.
import fs from "node:fs";
import { saveMemory, startR } from "../../../check/wasm/kit.mjs";

saveMemory();
const generated = new URL("../../../check/wasm/generated/", import.meta.url);
const R = startR((name) => fs.promises.readFile(new URL(name, generated)));

export async function handler(event) {
  const start = performance.now();
  const answer = (await R).eval(event.code ?? "R.version.string");
  return { answer, ms: Math.round(performance.now() - start), rss_mb: Math.round(process.memoryUsage().rss / 1e6) };
}
