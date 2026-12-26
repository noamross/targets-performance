// Builds, then asks the handler, the Node server and `wrangler dev` for answers.
import assert from "node:assert/strict";
import { execFileSync, spawn } from "node:child_process";
import net from "node:net";
import { handler } from "./handler.mjs";

process.chdir(import.meta.dirname);
const env = { ...process.env, WRANGLER_SEND_METRICS: "false" };

// A start that fails is tried again, and R's error text stays on the server.
let starts = 0;
const broken = handler(async () => {
  if (++starts === 1) throw new Error("secret");
  return { Module: { FS: { writeFile() {} } }, eval: (code) => code.startsWith("cat") ? "ERROR: secret" : "" };
});
const log = console.error;
console.error = () => {};
for (let i = 0; i < 2; i++) {
  const response = await broken(new Request("http://x/?species=Gentoo"));
  assert.equal(response.status, 500);
  assert.equal(await response.text(), "R failed\n");
}
assert.equal(starts, 2);

// R that ended, as after q() or a crash, is replaced for the next request.
let lives = 0;
const ends = handler(async () => {
  const life = ++lives;
  return {
    Module: { FS: { writeFile() {} } },
    eval: (code) => {
      if (life === 1 && code.startsWith("cat")) throw new Error("ExitStatus");
      return "{}";
    },
  };
});
for (const status of [500, 200, 200]) {
  assert.equal((await ends(new Request("http://x/?species=Gentoo"))).status, status);
}
console.error = log;
assert.equal(lives, 2);

execFileSync("bash", ["build.sh"], { stdio: "inherit" });

const freePort = () => new Promise((resolve) => {
  const server = net.createServer().listen(0, () => {
    const { port } = server.address();
    server.close(() => resolve(port));
  });
});
const port = await freePort(), devPort = await freePort(), inspector = await freePort();
const targets = [
  ["node", port, process.execPath,
    ["--liftoff-only", "--no-wasm-tier-up", "--no-wasm-dynamic-tiering", "server.mjs"]],
  ["wrangler dev", devPort, "node_modules/.bin/wrangler",
    ["dev", "--local", "--port", `${devPort}`, "--inspector-port", `${inspector}`,
      "--show-interactive-dev-session=false"]],
];
const label = `"); stop("x") # \\ é 🐧\n`;
const cases = [
  [{ species: "Gentoo" }, 200, { species: "Gentoo", n: 123, grams_per_mm: 54.6, label: "" }],
  [{ species: "Adelie", label }, 200, { species: "Adelie", n: 151, grams_per_mm: 32.8, label }],
  [{ species: 'Gentoo"); stop("x' }, 400, "Unknown species\n"],
  [{}, 400, "Unknown species\n"],
  [{ species: "Gentoo", label: "a".repeat(101) }, 400, "Bad label\n"],
];

let failed = false;
for (const [name, at, command, args] of targets) {
  // Its own process group, so that stopping it also stops what it started.
  const child = spawn(command, args, { env: { ...env, PORT: `${at}` }, detached: true });
  let said = "";
  child.stdout.on("data", (d) => (said += d));
  child.stderr.on("data", (d) => (said += d));
  const get = (query) => fetch(`http://localhost:${at}/?${new URLSearchParams(query)}`,
    { signal: AbortSignal.timeout(30000) });
  try {
    for (let tries = 0; ; tries++) {
      try {
        await get({});
        break;
      } catch (error) {
        if (tries === 100 || child.exitCode !== null) throw error;
        await new Promise((resolve) => setTimeout(resolve, 200));
      }
    }
    const times = [];
    for (const [query, status, expected] of cases) {
      const t0 = performance.now();
      const response = await get(query);
      const body = await response.text();
      if (status === 200) times.push(Math.round(performance.now() - t0));
      assert.equal(response.status, status, body);
      assert.deepEqual(status === 200 ? JSON.parse(body) : body, expected);
    }
    // A request line that is no URL must not stop the server. wrangler has its own parser.
    if (name === "node") {
      const first = await new Promise((resolve, reject) => {
        const socket = net.connect(at, "localhost", () =>
          socket.end("GET *:99999/ HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n"));
        socket.once("data", (data) => resolve(`${data}`.split("\r\n")[0]));
        socket.once("close", () => reject(new Error("No answer to a bad request line")));
        socket.once("error", reject);
      });
      assert.equal(first, "HTTP/1.1 400 Bad Request");
      assert.equal((await get({ species: "Gentoo" })).status, 200);
    }
    console.log(`ok ${name}: first answer ${times[0]} ms, later ${times[1]} ms`);
  } catch (error) {
    failed = true;
    console.log(`FAIL ${name}: ${error.message}\n${said.slice(-2000)}`);
  } finally {
    try {
      process.kill(-child.pid);
    } catch {
      // already gone
    }
  }
}
process.exit(failed ? 1 : 0);
