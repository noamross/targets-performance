import { startR } from "../../kit.mjs";

const generated = new URL("../../generated/", import.meta.url);
const start = performance.now();
let ready;

Deno.serve(async (request) => {
  const cold = !ready;
  ready ??= startR((name) => Deno.readFile(new URL(name, generated)));
  const R = await ready;
  const answer = R.eval(await request.text() || "R.version.string");
  return Response.json({ cold, ms: Math.round(performance.now() - start), answer });
});
