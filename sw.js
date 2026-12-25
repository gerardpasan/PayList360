// PayList360 service worker. Sube VERSION a la vez que en app.js y ?v= en index.html.
const VERSION='v4',CACHE='paylist360-'+VERSION;
const CORE=['./','app.css?v='+VERSION.slice(1),'app.js?v='+VERSION.slice(1),'core.js?v='+VERSION.slice(1),'export.js?v='+VERSION.slice(1),'aviso360.js?v='+VERSION.slice(1),'novedades.json','manifest.webmanifest','icon.svg','icon-192.png','fonts/manrope.woff2','fonts/jetbrains-700.woff2'];
self.addEventListener('install',e=>e.waitUntil(caches.open(CACHE).then(c=>Promise.all(CORE.map(u=>c.add(new Request(u,{cache:'reload'})).catch(()=>null)))).then(()=>self.skipWaiting())));
self.addEventListener('activate',e=>e.waitUntil(caches.keys().then(k=>Promise.all(k.filter(x=>x.startsWith('paylist360-')&&x!==CACHE).map(x=>caches.delete(x)))).then(()=>self.clients.claim())));
// Primero la red, y la copia guardada si no hay cobertura
self.addEventListener('fetch',e=>{const r=e.request;if(r.method!=='GET'||new URL(r.url).origin!==location.origin)return;
  e.respondWith(fetch(r.mode==='navigate'?r.url:r,{cache:'no-cache'}).then(x=>{if(x.ok){const c=x.clone();caches.open(CACHE).then(k=>k.put(r.mode==='navigate'?'./':r,c))}return x}).catch(()=>caches.match(r.mode==='navigate'?'./':r)))});
