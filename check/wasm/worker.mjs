import { createR } from "./host.mjs";
import kit from "./generated/kit.mjs";

// For tests only: it runs any R code that it receives.
let ready;

export default {
  // POST R code, get its printed output. GET /memory reports R's Wasm memory.
  async fetch(request) {
    const cold = !ready;
    ready ??= createR(kit);
    const R = await ready;
    if (new URL(request.url).pathname === "/memory") {
      return Response.json({ cold, r_memory_bytes: R.memory() });
    }
    const code = request.method === "POST" ? await request.text() : "R.version.string";
    let answer = "";
    try {
      answer = R.eval(code);
    } catch (e) {
      if (e?.status !== 0) throw e; // q() ends R with its exit status
    }
    return new Response(answer + "\n", { headers: { "x-cold-start": String(cold) } });
  },
};
