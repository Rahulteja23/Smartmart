// Network-only PWA. Never cache API responses, tokens, private pages or checkout records.
self.addEventListener('install',()=>self.skipWaiting());
self.addEventListener('activate',event=>event.waitUntil(self.clients.claim()));
self.addEventListener('fetch',event=>{const u=new URL(event.request.url);if(event.request.mode!=='navigate'||u.origin!==self.location.origin)return;event.respondWith(fetch(event.request,{cache:'no-store'}).catch(()=>new Response('<!doctype html><html lang="en"><meta charset="utf-8"><title>SmartMart offline</title><h1>SmartMart is offline</h1><p>Reconnect and reload. Shopping, checkout and staff operations require a live connection.</p></html>',{status:503,headers:{'Content-Type':'text/html; charset=utf-8','Cache-Control':'no-store'}})));});
