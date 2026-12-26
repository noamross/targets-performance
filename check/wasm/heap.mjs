// Print isolate JavaScript memory in MiB. Usage: node heap.mjs <wrangler-inspector-port>
// Wasm memory is not part of these numbers. GET /memory reports it.
import WebSocket from "ws";

const ws = new WebSocket(`ws://127.0.0.1:${process.argv[2]}/ws`);
ws.on("open", () => ws.send(JSON.stringify({ id: 1, method: "Runtime.getHeapUsage" })));
ws.on("message", (data) => {
  const m = JSON.parse(data);
  if (m.id !== 1) return;
  const { totalSize, embedderHeapUsedSize, backingStorageSize } = m.result;
  console.log(((totalSize + embedderHeapUsedSize + backingStorageSize) / 2 ** 20).toFixed(1));
  process.exit();
});
setTimeout(() => process.exit(1), 5000);
