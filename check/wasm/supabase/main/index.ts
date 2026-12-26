// Starts the R function in a worker with the limits of Supabase's hosted Edge Functions:
// https://supabase.com/docs/guides/functions/limits (2026-12-25)
Deno.serve(async (request) => {
  const limits = new URL(request.url).searchParams.get("limits") !== "off";
  try {
    const worker = await EdgeRuntime.userWorkers.create({
      servicePath: "/wasm/supabase/r",
      staticPatterns: ["/wasm/generated/**/*"], // static_files in config.toml
      memoryLimitMb: limits ? 256 : 2048,
      workerTimeoutMs: 150_000,
      cpuTimeSoftLimitMs: limits ? 2_000 : 60_000,
      cpuTimeHardLimitMs: limits ? 2_000 : 60_000,
      noModuleCache: false, forceCreate: false, envVars: [], context: { sourceMap: false },
    });
    return await worker.fetch(request);
  } catch (error) {
    return new Response(`worker failed: ${error}`, { status: 500 });
  }
});
