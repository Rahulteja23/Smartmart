import { useState } from 'react';
import { Link, Navigate } from 'react-router-dom';
import { useForm } from 'react-hook-form';
import { zodResolver } from '@hookform/resolvers/zod';
import { z } from 'zod';
import { LockKeyhole } from 'lucide-react';
import { Card } from '@/components/ui/card';
import { Button } from '@/components/ui/button';
import { useLanguage } from '@/features/advanced/language';
import { useAuth } from '@/features/auth-context';
import { supabase } from '@/lib/supabase';
import { canEnter, portalHome, type Portal } from '@/types/roles';
const names:Record<Portal,string>={customer:'Customer',employee:'Employee',superadmin:'Superadmin'};
const schema=z.object({email:z.string().trim().email(),password:z.string().min(1).max(256)});
type Fields=z.infer<typeof schema>;
export function Access({portal}:{portal:Portal}){
 const {t}=useLanguage();const auth=useAuth();const [message,setMessage]=useState('');
 const {register,handleSubmit,formState:{errors,isSubmitting}}=useForm<Fields>({resolver:zodResolver(schema)});
 if(auth.state==='ready'&&canEnter(auth.access,portal))return <Navigate to={portalHome(portal)} replace/>;
 async function submit(values:Fields){setMessage('');if(!supabase)return;try{const {error}=await supabase.auth.signInWithPassword(values);if(error)setMessage('Sign-in failed. Check your credentials and confirm your email.');}catch{setMessage('Could not connect. Try again.');}}
 return <div className="max-w-lg mx-auto px-4 py-10"><Card className="p-8"><span className="inline-flex bg-muted p-3 rounded-lg text-primary"><LockKeyhole size={26}/></span><h1 className="text-2xl font-bold mt-4">{names[portal]} access</h1>
 {auth.state==='unconfigured'?<p className="mt-4 text-sm">Authentication is unavailable. Configure the public Supabase URL and key in .env.local.</p>:auth.state==='loading'?<p role="status" className="mt-4">Checking session and permissions…</p>:auth.session?<><p role="alert" className="mt-4 text-sm">{auth.state==='error'?'Unable to verify your account permissions.': 'This account is not authorized for this portal.'}</p><div className="flex gap-2 mt-4"><Button onClick={auth.refresh} variant="outline">Retry access</Button><Button onClick={()=>void auth.signOut().catch(()=>setMessage('Sign-out failed. Please retry.'))}>Sign out</Button></div></>:<form className="mt-6 grid gap-4" onSubmit={handleSubmit(submit)}>
 <label className="grid gap-1 text-sm">Email<input className="border rounded-md p-2" type="email" autoComplete="email" {...register('email')}/>{errors.email&&<span role="alert">{t('invalid_email')}</span>}</label>
 <label className="grid gap-1 text-sm">Password<input className="border rounded-md p-2" type="password" autoComplete="current-password" {...register('password')}/>{errors.password&&<span role="alert">Enter your password.</span>}</label>
 <Button type="submit" disabled={isSubmitting}>{isSubmitting?'Signing in…':'Sign in'}</Button></form>}
 {message&&<p role="alert" className="mt-4 text-sm">{message}</p>}
 <div className="mt-6 flex flex-wrap gap-4 text-sm text-primary underline">{portal==='customer'&&<Link to="/register">{t('register_cta')}</Link>}<Link to="/forgot-password">{t('forgot_cta')}</Link><Link to="/">{t('home')}</Link></div>
 {portal!=='customer'&&<p className="mt-4 text-xs text-slate-600">Staff accounts are provisioned by a trusted administrator. Public registration never grants staff privileges.</p>}</Card></div>;
}
