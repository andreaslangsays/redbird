/* Redbird Web Service Worker for offline iPad / PWA operation */
const DSP_REVISION = '5f0ef1dd14dd9d2a';
const CACHE_PREFIX = 'redbird-web-' + self.registration.scope + '-';
const CACHE_NAME = CACHE_PREFIX + 'v12-' + DSP_REVISION;
const ASSETS = [
  './',
  './index.html',
  './studio.html',
  './style.css',
  './studio.css',
  './model.js',
  './audio.js',
  './app.js',
  './studio-model.js',
  './studio-audio.js',
  './studio-app.js',
  './native/player.js',
  './native/worklet.js',
  './native/sequencer.js',
  './native/engine.js',
  './native/redbird.wasm',
  './native/factory.pcm',
  './manifest.webmanifest'
];

self.addEventListener('install', event => {
  event.waitUntil(
    caches.open(CACHE_NAME).then(cache =>
      cache.addAll(ASSETS.map(asset => new Request(new URL(asset, self.registration.scope), {cache: 'reload'})))
    ).then(() => self.skipWaiting())
  );
});

self.addEventListener('activate', event => {
  event.waitUntil(
    caches.keys().then(keys =>
      Promise.all(keys.filter(k => k.startsWith(CACHE_PREFIX) && k !== CACHE_NAME).map(k => caches.delete(k)))
    ).then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', event => {
  if (event.request.method !== 'GET') return;
  event.respondWith(
    caches.open(CACHE_NAME).then(cache => cache.match(event.request)).then(cached => cached || fetch(event.request))
  );
});
