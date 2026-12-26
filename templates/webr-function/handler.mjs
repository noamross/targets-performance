// From a web request to the R function and back. Used by worker.mjs and server.mjs.
const species = ["Adelie", "Gentoo", "Chinstrap"];
const load = 'invisible(lapply(list.files("/repo/R", full.names = TRUE), source))';
const call = 'cat(answer("/tmp/request.json"))';

const reply = (status, body, type = "text/plain") =>
  new Response(body, { status, headers: { "content-type": `${type}; charset=utf-8` } });

const run = (R, code) => {
  const out = R.eval(code);
  if (out.startsWith("ERROR:")) throw new Error(out);
  return out;
};

export function handler(startR) {
  let ready;
  return async (request) => {
    const query = new URL(request.url).searchParams;
    const input = { species: query.get("species"), label: query.get("label") ?? "" };
    if (!species.includes(input.species)) return reply(400, "Unknown species\n");
    if (input.label.length > 100 || input.label.includes("\0")) return reply(400, "Bad label\n");
    try {
      ready ??= startR().then((R) => (run(R, load), R));
      const R = await ready;
      // Request text goes to R as data in a file, never as part of the code.
      // No await between writing and reading: requests share the file.
      R.Module.FS.writeFile("/tmp/request.json", JSON.stringify(input));
      return reply(200, run(R, call), "application/json");
    } catch (error) {
      // R may not have started, or has ended (q(), a crash), so the next request starts a new one.
      ready = undefined;
      console.error(error);
      return reply(500, "R failed\n");
    }
  };
}
