import React from 'react';
import ReactDOM from 'react-dom/client';
import { BrowserRouter } from 'react-router-dom';
import { Providers } from '@/app/providers';
import { App } from '@/app/app';
import './index.css';
ReactDOM.createRoot(document.getElementById('root')!).render(<React.StrictMode><Providers><BrowserRouter><App/></BrowserRouter></Providers></React.StrictMode>);

// Only opt-in production builds; no API or private record caching.
if(import.meta.env.PROD && 'serviceWorker' in navigator) window.addEventListener('load',()=>{if(import.meta.env.VITE_ENABLE_PWA==='true'){void navigator.serviceWorker.register('/sw.js').catch(()=>console.warn('PWA registration unavailable'));}else{void navigator.serviceWorker.getRegistrations().then(registrations=>Promise.all(registrations.filter(r=>[r.active,r.waiting,r.installing].some(w=>w?.scriptURL===new URL('/sw.js',location.origin).href)).map(r=>r.unregister()))).catch(()=>console.warn('PWA cleanup unavailable'));}});
