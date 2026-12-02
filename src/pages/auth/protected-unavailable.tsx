import { useState } from 'react';
import { Link, Outlet } from 'react-router-dom';
import { ShieldAlert } from 'lucide-react';
import { Card } from '@/components/ui/card';
import { Button } from '@/components/ui/button';
import { useAuth } from '@/features/auth-context';
import { canEnter, portalLogin, type Portal } from '@/types/roles';
export function RequirePortal({portal}:{portal:Portal}){
 const auth=useAuth();const [message,setMessage]=useState('');
 if(auth.state==='ready'&&canEnter(auth.access,portal))return <Outlet/>;
 if(auth.state==='loading')return <p className="p-6" role="status">Checking access…</p>;
 return <Card className="m-4 max-w-xl"><ShieldAlert className="text-primary" size={32}/><h1 className="text-xl font-bold mt-4">Access unavailable</h1><p className="text-sm mt-2">{auth.state==='unconfigured'?'Supabase is not configured.':auth.state==='signed-out'?'Sign in to continue.':auth.state==='error'?'Unable to verify permissions. Access is denied until verification succeeds.':'This account does not have access to this portal.'}</p><Link to={portalLogin(portal)} className="inline-block mt-4 underline text-primary">Portal sign-in</Link>{auth.session&&<div className="mt-4 flex gap-2"><Button variant="outline" onClick={auth.refresh}>Retry</Button><Button onClick={()=>void auth.signOut().catch(()=>setMessage('Sign-out failed. Please retry.'))}>Sign out</Button></div>}{message&&<p role="alert">{message}</p>}</Card>;
}
export function AuthorizedHome(){const auth=useAuth();const [message,setMessage]=useState('');return <Card className="m-4 max-w-2xl"><h1 className="text-2xl font-bold">Authorized workspace</h1><p className="mt-3">Signed in as {auth.session?.user.email}. Database role: <strong>{auth.access?.role}</strong>.</p><h2 className="mt-5 font-semibold">Assigned permissions</h2>{auth.access?.permissions.length?<ul className="mt-2 grid gap-1 sm:grid-cols-2 text-sm">{auth.access.permissions.map(p=><li key={p}>{p}</li>)}</ul>:<p className="text-sm mt-2">No staff permissions assigned.</p>}<p className="text-sm mt-4">Commerce and operational pages are implemented in later phases. This screen verifies portal access only.</p><Button className="mt-5" onClick={()=>void auth.signOut().catch(()=>setMessage('Sign-out failed. Please retry.'))}>Sign out</Button>{message&&<p role="alert">{message}</p>}</Card>}
export function ProtectedUnavailable(){return <Card className="m-4"><h1 className="text-xl font-bold">Feature not implemented yet</h1><p className="mt-2">This authorized portal route is reserved for a later phase. No operational actions are simulated.</p></Card>;}
