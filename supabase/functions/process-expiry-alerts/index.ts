import {admin,rpc,serve,HttpError} from '../_shared/http.ts';
serve(async req=>{const secret=Deno.env.get('ADVANCED_JOB_SECRET');if(!secret||secret.length<32||req.headers.get('Authorization')!==`Bearer ${secret}`)throw new HttpError(401,'Job authorization required');return {created:await rpc<number>(admin(),'advanced_alerts')};});
