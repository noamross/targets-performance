import { DurableObject, WorkerEntrypoint } from "cloudflare:workers";

const PORT = 8080;
const IDLE_MS = 2 * 60 * 1000;
const RSCRIPT = "/app/.rvenv/bin/Rscript";

// Lets R read and write one R2 bucket at http://bucket.local/<key>, without any keys in the container.
export class Bucket extends WorkerEntrypoint {
  async fetch(request) {
    const key = new URL(request.url).pathname.slice(1);
    if (request.method === "PUT") {
      await this.env.STORE.put(key, await request.arrayBuffer());
      return new Response(null, { status: 201 });
    }
    const object = await this.env.STORE.get(key);
    return object ? new Response(object.body) : new Response("Not found", { status: 404 });
  }
}

export class RContainer extends DurableObject {
  async start(options) {
    const { container } = this.ctx;
    await container.interceptOutboundHttp("bucket.local", this.ctx.exports.Bucket);
    container.start({ image: container.images.r, enableInternet: true, ...options });
    await container.setInactivityTimeout(IDLE_MS);
  }

  // Serve an app: start it on first use, then pass HTTP and WebSocket traffic through.
  async fetch(request) {
    const url = new URL(request.url);
    const [, app, ...rest] = url.pathname.split("/");
    if (!this.ctx.container.running) this.ready = undefined;
    this.ready ??= this.serve(app);
    await this.ready;
    url.protocol = "http:";
    url.pathname = `/${rest.join("/")}`;
    return this.ctx.container.getTcpPort(PORT).fetch(new Request(url, request));
  }

  async serve(app) {
    if (!this.ctx.container.running) {
      await this.start({
        instance: this.env.INSTANCE,
        entrypoint: [RSCRIPT, "/app/apps/serve.R", app, String(PORT)],
        env: { WORKERS: this.env.WORKERS },
      });
    }
    const url = `http://container/${app === "shiny" ? "" : "ping"}`;
    for (let i = 0; i < 300; i++) {
      try {
        const res = await this.ctx.container.getTcpPort(PORT).fetch(url);
        if (res.ok) return;
      } catch {
        if (!this.ctx.container.running) throw new Error(`${app} stopped while starting`);
      }
      await scheduler.wait(200);
    }
    throw new Error(`${app} did not answer in 60 s`);
  }

  // Run one command in a fresh container, then stop it.
  async run(command) {
    await this.start({ instance: this.env.INSTANCE, entrypoint: ["sleep", "infinity"] });
    try {
      const process = await this.ctx.container.exec(command, { cwd: "/app/job", stderr: "combined" });
      const { stdout, exitCode } = await process.output();
      return { exitCode, output: new TextDecoder().decode(stdout) };
    } finally {
      await this.ctx.container.destroy();
    }
  }
}

const APPS = ["plumber", "plumber2", "shiny"];

export default {
  async fetch(request, env) {
    const path = new URL(request.url).pathname;
    const app = path.split("/")[1];
    if (APPS.includes(app)) return env.R_CONTAINER.getByName(app).fetch(request);
    if (path === "/job" && request.method === "POST") {
      const result = await env.R_CONTAINER.getByName(crypto.randomUUID()).run([RSCRIPT, "run.R"]);
      return Response.json(result, { status: result.exitCode === 0 ? 200 : 500 });
    }
    return new Response(`Routes: ${APPS.map((a) => `/${a}/`).join(" ")} and POST /job\n`, { status: 404 });
  },
};
