// WebKit file URLs support local scripts but not fetch(file://...). Stream bounded
// blocks from the signed bundle, in order, and return a normal Fetch Response.
(() => {
  const files = WORLD_FILES;
  const total = Object.values(files).reduce((sum, [size]) => sum + size, 0);
  const loaded = new Map();
  let queue = Promise.resolve();
  const original = window.fetch;
  window.fetch = function(input, options) {
    const url = new URL(input.url || input, location.href);
    const name = url.pathname.split('/').pop();
    if (!Object.hasOwn(files, name)) return original.call(window, input, options);
    const [size, chunks] = files[name];
    const task = queue.then(async () => {
      const bytes = new Uint8Array(size);
      let offset = 0;
      window.rrLoad = encoded => {
        const part = atob(encoded);
        for (let i=0; i<part.length; i++) bytes[offset++] = part.charCodeAt(i);
        loaded.set(name, offset);
        const done = [...loaded.values()].reduce((a,b) => a+b, 0);
        window.webkit?.messageHandlers?.rally?.postMessage("load:" + Math.floor(95*done/total));
      };
      try {
        for (const src of chunks) await new Promise((resolve,reject) => {
          const s = document.createElement('script');
          s.onload = () => {s.remove(); resolve();};
          s.onerror = () => {s.remove(); reject(new Error(src));};
          s.src = src;
          document.head.appendChild(s);
        });
      } finally { delete window.rrLoad; }
      if (offset !== size) throw new Error('Invalid asset size');
      return new Response(bytes, {headers:{'Content-Length':String(size),
        'Content-Type':name.endsWith('.wasm')?'application/wasm':'application/octet-stream'}});
    });
    queue = task.catch(()=>{});
    return task;
  };
})();
