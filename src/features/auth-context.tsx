import { createContext, useContext, useEffect, useState, useCallback, type PropsWithChildren } from 'react';
import type { Session } from '@supabase/supabase-js';
import { z } from 'zod';
import { supabase } from '@/lib/supabase';
import { roleNames, portalForRole, type AccessSummary } from '@/types/roles';
const accessSchema = z.object({userId:z.string().uuid(),role:z.enum(roleNames),portal:z.enum(['customer','employee','superadmin']),permissions:z.array(z.string())});
type State = 'unconfigured'|'loading'|'signed-out'|'ready'|'denied'|'error';
type AuthState = {session:Session|null; access:AccessSummary|null; state:State; refresh:()=>void; signOut:()=>Promise<void>};
const AuthContext = createContext<AuthState | null>(null);
export function AuthProvider({children}:PropsWithChildren) {
  const [session,setSession] = useState<Session|null>(null);
  const [initialized,setInitialized] = useState(false);
  const [resolved,setResolved] = useState<{token:string; version:number; access:AccessSummary|null; state:'ready'|'denied'|'error'}|null>(null);
  const [version,setVersion] = useState(0);
  const refresh=useCallback(()=>setVersion(v=>v+1),[]);
  useEffect(()=>{
    if(!supabase) return;
    // Never await an RPC inside onAuthStateChange: perform it in the separate effect below.
    const {data:{subscription}}=supabase.auth.onAuthStateChange((_event,next)=>{
      setSession(next); setInitialized(true);
      // Invalidate even when the same token is emitted (role changes must not rely on JWT metadata).
      setVersion(v=>v+1);
    });
    return ()=>subscription.unsubscribe();
  },[]);
  useEffect(()=>{
    const client=supabase;
    if(!client||!session) return;
    let cancelled=false;
    const token=session.access_token;
    async function load(){
      try{
        const {data,error}=await client!.rpc('current_access');
        if(cancelled) return;
        if(error){setResolved({token,version,access:null,state:'error'});return;}
        const result=accessSchema.safeParse(data);
        if(!result.success||result.data.userId!==session!.user.id||portalForRole(result.data.role)!==result.data.portal){
          setResolved({token,version,access:null,state:'denied'});return;
        }
        setResolved({token,version,access:result.data,state:'ready'});
      }catch{if(!cancelled)setResolved({token,version,access:null,state:'error'});}
    }
    void load(); return ()=>{cancelled=true;};
  },[session,version]);
  useEffect(()=>{
    const onFocus=()=>refresh();
    window.addEventListener('focus',onFocus); return ()=>window.removeEventListener('focus',onFocus);
  },[refresh]);
  const valid=!!session&&resolved?.token===session.access_token&&resolved.version===version;
  const state:State=!supabase?'unconfigured':!initialized?'loading':!session?'signed-out':valid?resolved!.state:'loading';
  const signOut=useCallback(async()=>{
    if(!supabase)return;
    const {error}=await supabase.auth.signOut({scope:'local'});
    if(error)throw new Error('Sign-out failed. Please retry.');
  },[]);
  return <AuthContext.Provider value={{session,access:valid?resolved!.access:null,state,refresh,signOut}}>{children}</AuthContext.Provider>;
}
export function useAuth(){const value=useContext(AuthContext);if(!value)throw new Error('AuthProvider missing');return value;}
