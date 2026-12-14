const cacheName = 'zhaixing-games-v1'
const home = self.registration.scope
const assets = ['manifest.webmanifest', 'icon-180.png', 'icon-192.png', 'icon-512.png']
  .map(path => new URL(path, home).href)

self.addEventListener('install', event => {
  event.waitUntil((async () => {
    const cache = await caches.open(cacheName)
    await cache.addAll([home, ...assets].map(url => new Request(url, {cache: 'reload'})))
    await self.skipWaiting()
  })())
})

self.addEventListener('activate', event => {
  event.waitUntil(self.clients.claim())
})

// 榜单内嵌在首页。联网优先读取最新发布的快照，断网时保留上次可用的版本。
async function openHome() {
  const cache = await caches.open(cacheName)
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), 5000)
  try {
    const response = await fetch(home, {cache: 'no-cache', signal: controller.signal})
    if (!response.ok || response.redirected) return await cache.match(home) || response
    await cache.put(home, response.clone()).catch(() => {})
    return response
  } catch (error) {
    const saved = await cache.match(home)
    if (saved) return saved
    throw error
  } finally {
    clearTimeout(timer)
  }
}

self.addEventListener('fetch', event => {
  const request = event.request
  if (request.method !== 'GET') return
  const url = new URL(request.url)
  url.search = ''
  if (request.mode === 'navigate' && (url.href === home || url.href === home + 'index.html')) {
    event.respondWith(openHome())
  } else if (assets.includes(url.href)) {
    event.respondWith(caches.open(cacheName).then(async cache => await cache.match(url.href) || fetch(request)))
  }
})
