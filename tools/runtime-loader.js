// Inserted into the export's head. Only the Godot runtime uses this transport.
(() => {
  const prefix = "GARDEN_RUNTIME_PREFIX";
  const rawURL = "index.wasm";
  const directory = new URL(".", location.href);
  const cacheName = "sprout-idle-garden:runtime:" + directory.href;
  const release = document.querySelector('meta[name="application-version"]').content;
  const releaseHeader = "X-Sprout-Release";
  const mark = name => performance.mark("sprout-runtime-" + name);
  let format;
  for (const candidate of ["brotli", "gzip"]) {
    try {
      new DecompressionStream(candidate);
      format = candidate;
      break;
    } catch { /* Try the next native decoder. */ }
  }

  async function storePacked(cache, url, packedCopy) {
    // Cache the packed bytes while the other branch streams into the compiler.
    // A write that fails, or an old tab that finishes late, leaves newer releases alone.
    await cache.put(url, new Response(packedCopy.body, {headers: {[releaseHeader]: release}}));
    mark("stored");
    for (const request of await cache.keys()) {
      const key = new URL(request.url);
      const name = key.pathname.split("/").pop();
      if (new URL(".", key).href !== directory.href) continue;
      if (name.startsWith(prefix + "-") || !/^engine-[0-9a-f]{16}-(br|gz)\.bin$/.test(name)) continue;

      const previousRelease = (await cache.match(request))?.headers.get(releaseHeader);
      if (previousRelease && previousRelease.localeCompare(release, "en", {numeric: true}) < 0) {
        await cache.delete(request);
      }
    }
  }

  async function packedResponse(url) {
    let cache;
    try {
      cache = await caches.open(cacheName);
      const hit = await cache.match(url);
      if (hit?.ok && hit.body && !hit.bodyUsed) {
        mark("cache-hit");
        return hit;
      }
    } catch { /* Browsers with restricted storage can still play online. */ }
    const response = await fetch(url, {cache: "force-cache"});
    if (response.ok && response.body) {
      mark("fetched");
      // Cache persistence is optional. The foreground stream can start compiling immediately.
      if (cache) storePacked(cache, url, response.clone()).catch(() => {});
    }
    return response;
  }

  async function load() {
    if (format) {
      const suffix = format === "brotli" ? "-br.bin" : "-gz.bin";
      try {
        const response = await packedResponse(new URL(prefix + suffix, directory).href);
        if (response.ok && response.body) {
          const wasm = response.body.pipeThrough(new DecompressionStream(format));
          return new Response(wasm, {headers: {"Content-Type": "application/wasm"}});
        }
      } catch { /* The raw runtime also works if the packed asset is unavailable. */ }
    }
    const response = await fetch(rawURL);
    if (!response.ok) throw new Error("Could not download the game engine.");
    return response;
  }

  let pending;
  window.sproutLoadRuntime = () => {
    if (!pending) {
      pending = load().catch(error => {
        pending = undefined;
        throw error;
      });
    }
    return pending;
  };

  // A return link or second tab may only finish a sign-in. The usual game startup
  // retains its lock and requests the runtime itself if it actually opens a garden.
  async function prefetchForGameTab() {
    const query = new URLSearchParams(location.search);
    if (["oobCode", "link", "deep_link_id"].some(key => query.has(key))) return;
    if (navigator.locks?.query) {
      const {held} = await navigator.locks.query();
      if (held.some(lock => lock.name === "sprout-isle-active-v1")) return;
    }
    await window.sproutLoadRuntime();
  }
  prefetchForGameTab().catch(() => {}); // The regular startup path can retry after a failed prefetch.
})();
