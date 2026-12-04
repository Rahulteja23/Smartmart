import { useState } from 'react';
import { Link } from 'react-router-dom';
import { useForm } from 'react-hook-form';
import { zodResolver } from '@hookform/resolvers/zod';
import { z } from 'zod';
import { Card } from '@/components/ui/card';
import { Button } from '@/components/ui/button';
import { supabase } from '@/lib/supabase';
import { useLanguage } from '@/features/advanced/language';
import { useAuth } from '@/features/auth-context';
const password=z.string().min(12).max(128);
const schemas={register:z.object({fullName:z.string().trim().min(1).max(120),email:z.string().trim().email(),password}),forgot:z.object({email:z.string().trim().email()}),reset:z.object({password})};
type Mode=keyof typeof schemas;
type FormValues={fullName?:string; email?:string; password?:string};
const titles:Record<Mode,string>={register:'Create customer account',forgot:'Recover your password',reset:'Set a new password'};
export function AccountAction({mode}:{mode:Mode}){
 const {t}=useLanguage();const [message,setMessage]=useState('');const auth=useAuth();
 const {register,handleSubmit,formState:{errors,isSubmitting}}=useForm<FormValues>({resolver:zodResolver(schemas[mode] as z.ZodType<FormValues>)});
 async function submit(raw:FormValues){setMessage('');const client=supabase;if(!client)return;
 try{
  if(mode==='register'){const v=schemas.register.parse(raw);const {error}=await client.auth.signUp({email:v.email,password:v.password,options:{data:{full_name:v.fullName},emailRedirectTo:window.location.origin+'/login'}});setMessage(error?'Registration could not be completed. Please retry.':'If registration is eligible, check your email for a confirmation link.');}
  if(mode==='forgot'){const v=schemas.forgot.parse(raw);await client.auth.resetPasswordForEmail(v.email,{redirectTo:window.location.origin+'/reset-password'});setMessage('If an eligible account exists, a recovery link will be sent. Check your inbox.');}
  if(mode==='reset'){if(!auth.session){setMessage('Open a valid password recovery link first.');return;}const v=schemas.reset.parse(raw);const {error}=await client.auth.updateUser({password:v.password});setMessage(error?'Password update failed. Request a new recovery link or retry.':'Password updated. You can return to sign-in.');}
 }catch{setMessage('Request could not be completed. Please retry.');}}
 const blocked=!supabase||(mode==='reset'&&!auth.session)||(mode==='register'&&!!auth.session);
 return <div className="max-w-lg mx-auto px-4 py-10"><Card className="p-8"><h1 className="text-2xl font-bold">{titles[mode]}</h1>
 {blocked?<p className="mt-4" role="status">{!supabase?'Configure Supabase before continuing.':mode==='reset'?(auth.state==='loading'?'Checking recovery session…':'Open a valid password recovery link first.'): 'Sign out before creating a new account.'}</p>:<form className="grid gap-4 mt-6" onSubmit={handleSubmit(submit)}>
 {mode==='register'&&<label className="grid gap-1 text-sm">Full name<input className="border rounded-md p-2" autoComplete="name" {...register('fullName')}/>{errors.fullName&&<span role="alert">Enter your name (up to 120 characters).</span>}</label>}
 {mode!=='reset'&&<label className="grid gap-1 text-sm">Email<input className="border rounded-md p-2" type="email" autoComplete="email" {...register('email')}/>{errors.email&&<span role="alert">{t('invalid_email')}</span>}</label>}
 {mode!=='forgot'&&<label className="grid gap-1 text-sm">Password (at least 12 characters)<input className="border rounded-md p-2" type="password" autoComplete="new-password" {...register('password')}/>{errors.password&&<span role="alert">{t('invalid_password')}</span>}</label>}
 <Button type="submit" disabled={isSubmitting}>{isSubmitting?'Submitting…':titles[mode]}</Button></form>}
 {message&&<p className="mt-4 text-sm" role="status">{message}</p>}<Link className="inline-block mt-5 text-primary underline" to="/login">Return to sign-in</Link></Card></div>;
}
