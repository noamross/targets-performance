// Run the examples of one package in webR on Node: the same R code as elsewhere, with 60 instead of
// 20 seconds for each, because WebAssembly is slower.
// Usage: node run.mjs <examples.rds> <package>     needs `npm ci` in check/wasm
import fs from "node:fs";
import { Session } from "../wasm/webr/session.mjs";

const [file, name] = [fs.realpathSync(process.argv[2]), process.argv[3]];
const near = (path) => fs.readFileSync(new URL(path, import.meta.url));
const known = near("../install/sets/matrix.txt").toString().split("\n").filter(Boolean);
const quoted = JSON.stringify(name);
const R = new Session({
  known, limit: 90,
  files: { "/tmp/examples.rds": fs.readFileSync(file), "/tmp/topics.R": near("topics.R") },
  setup: `source("/tmp/topics.R"); topics <- readRDS("/tmp/examples.rds")[[${quoted}]]`,
});
const fail = (topic, why) => `EX|${name}|${topic}|fail||${why.replace(/[|\s]+/g, " ").slice(0, 160)}`;
const examples = (topic) => `paste(utils::capture.output(run_topics(${quoted}, topics[${JSON.stringify(topic)}], limit = 60)), collapse = "\\n")`;

await R.start();
const topics = await R.webR.evalRRaw("as.character(names(topics))", "string[]");
await R.install([name]);
if (!(await R.webR.evalRBoolean(`${quoted} %in% rownames(installed.packages())`))) {
  console.log(fail("(load)", "no binary in the webR repository"));
  process.exit(0);
}
const load = await R.run(`utils::capture.output(run_topics(${quoted}, list()))`).catch((error) => fail("(load)", error.message));
console.log(load);
for (const topic of load.includes("|fail|") ? [] : topics) {
  const out = await R.run(examples(topic)).catch((error) => fail(topic, error.message));
  console.log(out.split("\n").findLast((line) => line.startsWith("EX|")));
}
process.exit(0);
