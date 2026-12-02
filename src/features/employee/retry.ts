export type PendingAttempt={fingerprint:string;key:string};
// Only an opaque request digest and random key are stored; no address, support message, or credentials.
export async function fingerprint(input:unknown){const bytes=await crypto.subtle.digest('SHA-256',new TextEncoder().encode(JSON.stringify(input)));return Array.from(new Uint8Array(bytes)).map(n=>n.toString(16).padStart(2,'0')).join('');}
export function loadAttempt(scope:string):PendingAttempt|null{try{const raw=sessionStorage.getItem(scope);if(!raw)return null;const p=JSON.parse(raw);return typeof p.fingerprint==='string'&&/^[a-f0-9]{64}$/.test(p.fingerprint)&&typeof p.key==='string'&&/^[0-9a-f-]{36}$/i.test(p.key)?p:null;}catch{return null;}}
export function saveAttempt(scope:string,p:PendingAttempt|null){try{if(p)sessionStorage.setItem(scope,JSON.stringify(p));else sessionStorage.removeItem(scope);}catch{/* storage may be disabled; in-memory key still used */}}
