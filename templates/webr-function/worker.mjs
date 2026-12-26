// Cloudflare Worker: GET /?species=Gentoo&label=any+text
import { handler } from "./handler.mjs";
import { createR } from "./webr/host.mjs";
import kit from "./webr/generated/kit.mjs";

export default { fetch: handler(() => createR(kit)) };
