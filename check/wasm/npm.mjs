// Run an R script of a repository with the webr package. Works in Node and Deno.
// Usage: npm.mjs <repo> <script>     start it in a writable folder: package downloads go there
import { WebR } from "webr";
import { packagesOf } from "./packages.mjs";

const [repo, script] = process.argv.slice(2);
const start = performance.now();
const step = (what) => console.error(`${((performance.now() - start) / 1000).toFixed(1)} s: ${what}`);

const webR = new WebR({ interactive: false });
await webR.init();
step(`R ${webR.versionR} started`);
const packages = packagesOf(repo, script);
if (packages.length) {
  await webR.installPackages(packages, { quiet: true });
  const names = packages.map((name) => JSON.stringify(name)).join(", ");
  const missing = await webR.evalRString(
    `paste(Filter(\\(p) !nzchar(system.file(package = p)), c(${names})), collapse = " ")`,
  );
  step(`packages installed: ${packages.join(" ")}${missing && `. webR does not have: ${missing}`}`);
}
await webR.FS.mkdir("/repo");
await webR.FS.mount("NODEFS", { root: repo }, "/repo");

// webR fails on messages that have several parts, as cli and lifecycle make, when it captures them.
// Without capturing it does not pass errors on either, so R says whether the script worked.
const worked = await webR.evalRBoolean(`tryCatch({
  setwd("/repo")
  source(${JSON.stringify(script)})
  TRUE
}, error = function(e) {
  message("Error: ", paste(conditionMessage(e), collapse = " "))
  FALSE
})`, { captureConditions: false }).catch((error) => {
  if (/exit\(0\)/.test(error.message)) return true; // the script called quit()
  console.error(`webR stopped: ${error.message}`);
});
step("script ended");
process.exit(worked ? 0 : 1);
