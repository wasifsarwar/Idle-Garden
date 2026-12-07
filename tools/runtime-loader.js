// Inserted into the export's head. Only the Godot runtime uses this transport.
(() => {
  const prefix = "GARDEN_RUNTIME_PREFIX";
  const rawURL = "index.wasm";
  let format;
  for (const candidate of ["brotli", "gzip"]) {
    try {
      new DecompressionStream(candidate);
      format = candidate;
      break;
    } catch { /* Try the next native decoder. */ }
  }

  async function load() {
    if (format) {
      const suffix = format === "brotli" ? "-br.bin" : "-gz.bin";
      try {
        const response = await fetch(prefix + suffix, {cache: "force-cache"});
        if (response.ok && response.body) {
          return new Response(response.body.pipeThrough(new DecompressionStream(format)), {
            headers: {"Content-Type": "application/wasm"}
          });
        }
      } catch { /* The raw runtime also works if the packed asset is unavailable. */ }
    }
    const response = await fetch(rawURL);
    if (!response.ok) throw new Error("Could not download the game engine.");
    return response;
  }

  let pending;
  window.sproutLoadRuntime = () => {
    if (!pending) pending = load().catch(error => {
      pending = undefined;
      throw error;
    });
    return pending;
  };
  // A return link or second tab may only finish a sign-in. The usual game startup
  // retains its lock and requests the runtime itself if it actually opens a garden.
  (async () => {
    const query = new URLSearchParams(location.search);
    if (["oobCode", "link", "deep_link_id"].some(key => query.has(key))) return;
    if (navigator.locks?.query) {
      const {held} = await navigator.locks.query();
      if (held.some(lock => lock.name === "sprout-isle-active-v1")) return;
    }
    await window.sproutLoadRuntime();
  })().catch(() => {}); // A speculative load must not prevent the normal startup retry.
})();
