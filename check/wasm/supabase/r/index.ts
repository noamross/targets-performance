import { startR } from "../../kit.mjs";

const generated = new URL("../../generated/", import.meta.url);
const start = performance.now();
let ready;

Deno.serve(async (request) => {
  const cold = !ready;
  ready ??= startR((name) => Deno.readFile(new URL(name, generated)));
  const R = await ready;
  let answer = "";
  try {
    answer = R.eval(await request.text() || "R.version.string");
  } catch (e) {
    if (e?.status !== 0) throw e; // q() ends R with its exit status
  }
  return Response.json({ cold, ms: Math.round(performance.now() - start), answer });
});
