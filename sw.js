'use strict';
const CACHE='elemental-duo-v095-mobile-1';
const ROOT=new URL('./',self.location.href).href;
const PAGE=new URL('index.html',ROOT).href;
const ASSETS=['index.html','manifest.webmanifest','icon-192.png','icon-512.png','global.css','global.js','global-config.js'].map(x=>new URL(x,ROOT).href);
self.addEventListener('install',e=>e.waitUntil(caches.open(CACHE).then(c=>c.addAll(ASSETS)).then(()=>self.skipWaiting())));
self.addEventListener('activate',e=>e.waitUntil(caches.keys().then(keys=>Promise.all(keys.filter(k=>k.startsWith('elemental-duo-v')&&k!==CACHE).map(k=>caches.delete(k)))).then(()=>self.clients.claim())));
self.addEventListener('fetch',e=>{
 const req=e.request,url=new URL(req.url);if(req.method!=='GET'||!url.href.startsWith(ROOT))return;
 if(req.mode==='navigate'&&(url.pathname===new URL(ROOT).pathname||url.pathname===new URL(PAGE).pathname)){
   e.respondWith((async()=>{try{let res=await fetch(req,{cache:'no-store'});if(res.ok){let c=await caches.open(CACHE);await c.put(PAGE,res.clone());return res;}return res;}catch{return (await caches.match(PAGE))||Response.error();}})());
 }else if(ASSETS.includes(url.href)){e.respondWith(fetch(req).then(async r=>{if(r.ok){let c=await caches.open(CACHE);await c.put(req,r.clone());}return r;}).catch(async()=>await caches.match(req)||Response.error()));}
});
