// Test a running app: does it answer, does async work, does it stay responsive under load?
// Usage: node client.mjs <plumber|plumber2|shiny> <base-url>    prints APP|app|metric|value
const [app, base] = process.argv.slice(2);
const N = 4;
const now = () => performance.now();
const median = (x) => [...x].sort((a, b) => a - b)[Math.floor(x.length / 2)];
const say = (metric, value) => console.log(`APP|${app}|${metric}|${value}`);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const together = async (jobs) => {
  const t = now();
  const out = await Promise.all(jobs.map((job) => job()));
  return [((now() - t) / 1000).toFixed(2), out];
};
// Median latency of `probe` for as long as `work` is running.
const latencyDuring = async (probe, work) => {
  let busy = true;
  const done = work().finally(() => (busy = false));
  const times = [];
  await sleep(150);
  while (busy) {
    const t = now();
    await probe();
    times.push(now() - t);
    await sleep(50);
  }
  return [median(times).toFixed(0), await done];
};

async function http() {
  const get = async (path) => {
    const res = await fetch(base + path);
    if (!res.ok) throw new Error(`${res.status} from ${path}: ${(await res.text()).slice(0, 200)}`);
    return res.json();
  };
  await get("/ping");
  const idle = [];
  for (let i = 0; i < 20; i++) {
    const t = now();
    await get("/ping");
    idle.push(now() - t);
  }
  say("idle_ms", median(idle).toFixed(0));
  const [sync] = await together(Array(N).fill(() => get("/sync?secs=1")));
  say(`sync${N}_s`, sync);
  const four = () => together(Array(N).fill(() => get("/async?secs=1")));
  say(`async${N}_first_s`, (await four())[0]); // each worker loads its packages at its first task
  const [during, [seconds, replies]] = await latencyDuring(() => get("/ping"), four);
  say(`async${N}_s`, seconds);
  say("processes", new Set(replies.map((r) => r.pid)).size);
  say("latency_during_async_ms", during);
}

// A minimal Shiny browser session over its WebSocket.
async function session() {
  const ws = new WebSocket(`${base.replace(/^http/, "ws")}/websocket/`);
  const values = {};
  const waiting = [];
  let clicks = 0, finished = 0;
  ws.onmessage = ({ data }) => {
    const message = JSON.parse(data);
    Object.assign(values, message.values);
    if (message.values?.slow) finished++;
    const errors = Object.values(message.errors ?? {}).filter((e) => !e.type?.includes("shiny.silent.error"));
    if (errors.length) console.error(JSON.stringify(errors));
    for (const w of [...waiting]) if (w.test(values)) (waiting.splice(waiting.indexOf(w), 1), w.done());
  };
  await new Promise((ok, no) => { ws.onopen = ok; ws.onerror = () => no(new Error("WebSocket failed")); });
  const until = (test) => new Promise((done, no) => {
    if (test(values)) return done();
    waiting.push({ test, done });
    setTimeout(() => no(new Error("Shiny did not answer in 60 s")), 60000).unref();
  });
  const send = (method, data) => ws.send(JSON.stringify({ method, data }));
  const hidden = Object.fromEntries(["fast", "slow"].map((o) => [`.clientdata_output_${o}_hidden`, false]));
  send("init", { "go:shiny.action": 0, n: 1, secs: 1, ...hidden, ".clientdata_url_search": "" });
  await until((v) => v.fast === "n is 1");
  return {
    fast: (n) => (send("update", { n }), until((v) => v.fast === `n is ${n}`)),
    slow: async () => {
      const before = finished;
      send("update", { "go:shiny.action": ++clicks });
      await until(() => finished > before);
      return values.slow;
    },
    close: () => ws.close(),
  };
}

async function shiny() {
  const page = await fetch(base + "/");
  if (!page.ok) throw new Error(`${page.status} from /`);
  const t = now();
  const users = await Promise.all(Array(N + 1).fill(0).map(session));
  say("sessions_open", users.length);
  say("session_start_ms", (now() - t).toFixed(0));
  const probe = users.pop();
  let n = 1;
  const idle = [];
  for (let i = 0; i < 20; i++) {
    const s = now();
    await probe.fast(++n);
    idle.push(now() - s);
  }
  say("idle_ms", median(idle).toFixed(0));
  const four = () => together(users.map((u) => () => u.slow()));
  say(`async${N}_first_s`, (await four())[0]);
  const [during, [seconds, replies]] = await latencyDuring(() => probe.fast(++n), four);
  say(`async${N}_s`, seconds);
  say("processes", new Set(replies).size);
  say("latency_during_async_ms", during);
  [...users, probe].forEach((u) => u.close());
}

try {
  await (app === "shiny" ? shiny() : http());
  say("result", "ok");
} catch (e) {
  say("result", `fail: ${e.message}`);
  process.exitCode = 1;
}
process.exit();
