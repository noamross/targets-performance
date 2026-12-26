// The function of worker.mjs, served by Node or Deno over HTTP.
import fs from "node:fs";
import http from "node:http";
import { handler } from "./handler.mjs";
import { saveMemory, startR } from "./webr/kit.mjs";

saveMemory();
const generated = new URL("webr/generated/", import.meta.url);
const answer = handler(() => startR((name) => fs.promises.readFile(new URL(name, generated))));
const port = Number(process.env.PORT ?? 8000);

http.createServer(async (req, res) => {
  let request;
  try {
    request = new Request(`http://localhost${req.url}`);
  } catch {
    return res.writeHead(400).end("Bad request\n"); // an error here would stop the server
  }
  const response = await answer(request);
  res.writeHead(response.status, Object.fromEntries(response.headers));
  res.end(await response.text());
}).listen(port, () => console.log(`Listening on port ${port}`));
