// PayList360 service worker. Sube VERSION a la vez que en app.js y ?v= en index.html.
const VERSION='v22',CACHE='paylist360-'+VERSION;
const CORE=['./','app.css?v='+VERSION.slice(1),'app.js?v='+VERSION.slice(1),'core.js?v='+VERSION.slice(1),'export.js?v='+VERSION.slice(1),'aviso360.js?v='+VERSION.slice(1),'saludo360.js?v='+VERSION.slice(1),'saludo360.css?v='+VERSION.slice(1),'saludos.js?v='+VERSION.slice(1),'colores360.js?v='+VERSION.slice(1),'novedades.json','manifest.webmanifest','icon.svg','icon-192.png','fonts/manrope.woff2','fonts/jetbrains-700.woff2'];
self.addEventListener('install',e=>e.waitUntil(caches.open(CACHE).then(c=>Promise.all(CORE.map(u=>c.add(new Request(u,{cache:'reload'})).catch(()=>null)))).then(()=>self.skipWaiting())));
self.addEventListener('activate',e=>e.waitUntil(caches.keys().then(k=>Promise.all(k.filter(x=>x.startsWith('paylist360-')&&x!==CACHE).map(x=>caches.delete(x)))).then(()=>self.clients.claim())));
// Primero la red, y la copia guardada si no hay cobertura
self.addEventListener('fetch',e=>{const r=e.request;if(r.method!=='GET'||new URL(r.url).origin!==location.origin)return;
  e.respondWith(fetch(r.mode==='navigate'?r.url:r,{cache:'no-cache'}).then(x=>{if(x.ok){const c=x.clone();caches.open(CACHE).then(k=>k.put(r.mode==='navigate'?'./':r,c))}return x}).catch(()=>caches.match(r.mode==='navigate'?'./':r)))});
// Aviso a quien organiza: alguien ha apuntado un pago o ha contestado
self.addEventListener('push',e=>{let d={};try{d=e.data.json()}catch{}e.waitUntil(Promise.all([self.registration.showNotification(String(d.title||'PayList360'),{body:String(d.body||'Hay novedades en tus pagos.'),icon:'icon-192.png',lang:'es',data:{u:'./#confirmar'}}),self.clients.matchAll({type:'window'}).then(l=>l.forEach(c=>c.postMessage({t:'pago'})))]))});
self.addEventListener('notificationclick',e=>{e.notification.close();const u=new URL('./#confirmar',self.registration.scope).href;e.waitUntil(self.clients.matchAll({type:'window',includeUncontrolled:true}).then(l=>{const c=l.find(x=>!x.url.includes('#p='));return c?c.focus().then(x=>x.navigate?x.navigate(u):0):self.clients.openWindow(u)}))});
