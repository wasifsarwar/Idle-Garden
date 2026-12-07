// The offline packager replaces this marker with the game's embedded gzip assets.
const gardenFiles = __GARDEN_EMBEDDED_FILES__;
const fetchFromNetwork = window.fetch.bind(window);

window.fetch = async function(request, options) {
  const url = new URL(request.url || String(request), document.baseURI);
  const name = url.pathname.split("/").pop();
  if (url.origin !== location.origin || !Object.hasOwn(gardenFiles, name)) {
    return fetchFromNetwork(request, options);
  }

  const compressed = Uint8Array.from(atob(gardenFiles[name]), c => c.charCodeAt(0));
  const bytes = new Blob([compressed]).stream().pipeThrough(new DecompressionStream("gzip"));
  const type = name.endsWith(".wasm") ? "application/wasm" : "application/octet-stream";
  return new Response(bytes, {headers: {"Content-Type": type}});
};
