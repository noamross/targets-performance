// Runs webR's R in the current isolate: no Web Worker, no eval, no runtime Wasm compile.
// `kit` holds everything that must exist before R starts (see build.mjs).
import start from "./generated/R.mjs";

export async function createR(kit, { onLibrary, onCode, onSignature } = {}) {
  const lines = []; // the last of what R prints, for error messages
  const keep = (text) => lines.push(text) > 50 && lines.shift();
  const Module = {
    preRun: [],
    noInitialRun: true,
    noExitRuntime: true,
    noImageDecoding: true,
    noAudioDecoding: true,
    noWasmDecoding: true,
    locateFile: (path) => path,
    print: keep,
    printErr: keep,
    instantiateWasm(info, done) {
      done(new WebAssembly.Instance(kit.wasm, info), kit.wasm);
      return {};
    },
    // R's console and event hooks. Nothing here can block, so R runs without a REPL.
    webr: {
      setPrompt() {},
      handleEvents() {},
      dataViewer() {},
      readConsole: () => 0,
      evalJs() {
        throw new Error("webr::eval_js() is not available in this host");
      },
    },
  };
  const hooks = {
    library: (path, read) => kit.library(path) ?? onLibrary?.(path, read),
    code(source) {
      const fn = kit.code.get(source) ?? onCode?.(source);
      if (!fn) throw new Error(`No prebuilt JavaScript for: ${source.slice(0, 80)}`);
      return fn;
    },
    wrap(func, signature) {
      const wasm = kit.wrappers.get(signature) ?? onSignature?.(signature);
      if (!wasm) throw new Error(`No prebuilt wrapper for signature: ${signature}`);
      return new WebAssembly.Instance(wasm, { e: { f: func } }).exports.f;
    },
  };
  globalThis.Module = Module;
  Module.preRun.push(() => {
    const { FS, ENV } = Module;
    for (const [path, start, end] of kit.files.index) {
      const slash = path.lastIndexOf("/");
      try {
        FS.mkdirTree(path.slice(0, slash));
        FS.createDataFile(path.slice(0, slash), path.slice(slash + 1),
          kit.files.data.subarray(start, end), true, true, true);
      } catch (e) {
        throw new Error(`Cannot create ${path}: errno ${e.errno}`);
      }
    }
    FS.mkdirTree("/home/web_user");
    Object.assign(ENV, {
      HOME: "/home/web_user", R_HOME: "/usr/lib/R", R_ENABLE_JIT: "0",
      FONTCONFIG_PATH: "/etc/fonts", WEBR: "1", TZ: "UTC",
    });
  });
  await new Promise((resolve, reject) => {
    Module.onRuntimeInitialized = resolve;
    Module.onAbort = (why) => reject(new Error(`R aborted: ${why}`));
    start(Module, hooks);
  });

  const args = ["R", "--quiet", "--no-save", "--no-readline"];
  const argv = Module._malloc(4 * (args.length + 1));
  args.forEach((arg, i) => Module.setValue(argv + 4 * i, Module.allocateUTF8(arg), "*"));
  Module._Rf_initialize_R(args.length, argv);
  Module._setup_Rmainloop();

  // Call an R function of one string and return one string. Errors come back as text.
  const call = (fn, text) => {
    const m = Module;
    const pfn = m.allocateUTF8(fn), ptext = m.allocateUTF8(text), perr = m._malloc(4);
    try {
      const str = m._Rf_protect(m._Rf_mkString(ptext));
      const lang = m._Rf_protect(m._Rf_lang2(m._Rf_install(pfn), str));
      const ans = m._R_tryEval(lang, m.getValue(m._R_GlobalEnv, "*"), perr);
      const failed = m.getValue(perr, "i32");
      m._Rf_unprotect(2);
      if (failed) throw new Error(`R error in ${fn}(): ${lines.slice(-5).join("\n")}`);
      return m.UTF8ToString(m._R_CHAR(m._STRING_ELT(ans, 0)));
    } finally {
      [pfn, ptext, perr].forEach((p) => m._free(p));
    }
  };
  Module.FS.writeFile("/tmp/host.R", `
.host_eval <- function(code) {
  out <- utils::capture.output(res <- tryCatch(
    withVisible(eval(parse(text = code), globalenv())),
    error = function(e) structure(list(e), class = "host_error")
  ))
  if (inherits(res, "host_error")) return(paste0("ERROR: ", conditionMessage(res[[1]])))
  if (isTRUE(res$visible)) out <- c(out, utils::capture.output(print(res$value)))
  paste(out, collapse = "\\n")
}`);
  const source = Module._Rf_protect(Module._Rf_lang2(
    Module._Rf_install(Module.allocateUTF8("source")),
    Module._Rf_mkString(Module.allocateUTF8("/tmp/host.R"))));
  Module._R_tryEval(source, Module.getValue(Module._R_GlobalEnv, "*"), 0);

  return {
    Module,
    lines,
    eval: (code) => call(".host_eval", code),
    memory: () => globalThis.wasmMemory.buffer.byteLength,
  };
}
