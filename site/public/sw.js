// Lets nagi. open without internet, showing the last forecasts it saved.
// Always asks the network first, so a new version is never held back.
const shell = 'nagi-shell';

self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (e) => e.waitUntil(self.clients.claim()));
self.addEventListener('fetch', (e) => {
  const url = new URL(e.request.url);
  // Weather pictures are large and soon out of date, so they are not kept.
  if (e.request.method !== 'GET' || url.origin !== location.origin || url.pathname.includes('/wx/')) return;
  const key = url.origin + url.pathname;
  e.respondWith((async () => {
    try {
      const got = await fetch(e.request);
      if (got.ok) {
        const copy = got.clone();
        e.waitUntil(caches.open(shell).then((c) => c.put(key, copy)).catch(() => {}));
      }
      return got;
    } catch (problem) {
      const kept = await caches.match(key, { cacheName: shell });
      if (kept) return kept;
      throw problem;
    }
  })());
});
