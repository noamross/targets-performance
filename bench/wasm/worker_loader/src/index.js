// Loads R and an R package set at run time, from files, into a Dynamic Worker.
// In production the files would come from R2, so new package sets need no deploy.
export default {
  async fetch(request, env) {
    const file = (name) => env.ASSETS.fetch(`http://assets/${name}`);
    const set = new URL(request.url).searchParams.get("set") ?? "default";
    const worker = env.LOADER.get(`webr-${set}`, async () => {
      const modules = {};
      const names = await (await file("modules.json")).json();
      await Promise.all(names.map(async (name) => {
        const res = await file(name);
        if (name.endsWith(".wasm")) modules[name] = { wasm: await res.arrayBuffer() };
        else if (name.endsWith(".bin")) modules[name] = { data: await res.arrayBuffer() };
        else if (name.endsWith(".json")) modules[name] = { json: await res.json() };
        else modules[name] = { js: await res.text() };
      }));
      return { compatibilityDate: "2026-12-01", mainModule: "worker.mjs", modules };
    });
    return worker.getEntrypoint().fetch(request);
  },
};
