// Run small pieces of R in webR on Node, each with a time limit. A crash or a hang ends only that
// piece: the next one gets a new session. When an error names a package that is not installed yet,
// the package is installed and the piece runs again, because the other environments have them all.
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { createRequire } from "node:module";

const { WebR } = createRequire(new URL("../../../check/wasm/package.json", import.meta.url))("webr"); // installed there

// `setup` is R code that defines what the pieces use, `known` the package names to look for in errors.
export class Session {
  constructor({ setup, files = {}, known, packages = [], limit = 60 }) {
    process.chdir(fs.mkdtempSync(path.join(os.tmpdir(), "webr"))); // package downloads write here
    Object.assign(this, { setup, files, known: new Set(known), packages: new Set(packages), limit });
  }

  async start() {
    this.webR = new WebR({ interactive: false });
    await this.webR.init();
    for (const [name, bytes] of Object.entries(this.files)) await this.webR.FS.writeFile(name, bytes);
    await this.webR.evalRVoid(this.setup);
    await this.install([...this.packages]);
  }

  async install(names) {
    if (names.length) await this.webR.installPackages(names, { quiet: true });
    names.forEach((name) => this.packages.add(name));
  }

  // Returns the text that `code` evaluates to, or throws when webR crashes or runs out of time.
  async run(code) {
    if (!this.webR) await this.start();
    for (let round = 0; ; round++) {
      let timer;
      const late = new Promise((_, no) => { timer = setTimeout(() => no(new Error("ran out of time")), this.limit * 1000); });
      let out;
      try {
        // Without this option webR fails on messages that have several parts, as cli makes them.
        out = await Promise.race([this.webR.evalRString(code, { captureConditions: false }), late]);
      } catch (error) {
        this.webR.close();
        this.webR = null;
        throw error;
      } finally {
        clearTimeout(timer);
      }
      const named = /\|fail\|/.test(out) ? out.match(/[A-Za-z][\w.]*\w/g) : [];
      const missing = [...new Set(named)].filter((name) => this.known.has(name) && !this.packages.has(name));
      if (!missing.length || round === 6) return out;
      await this.install(missing);
    }
  }
}
