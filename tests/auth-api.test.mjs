// Optional live local test. Keys are read from shell env only, never VITE_ service keys.
import test from 'node:test';
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
const url=process.env.SMARTMART_TEST_URL||'http://127.0.0.1:54321';
const anon=process.env.SMARTMART_TEST_ANON_KEY;
const admin=process.env.SMARTMART_TEST_SERVICE_ROLE_KEY;
test('live Supabase login, customer default role, REST RLS, and logout',async()=>{
 assert.ok(['127.0.0.1','localhost','[::1]'].includes(new URL(url).hostname),'Only run against local disposable Supabase');
 assert.ok(anon&&admin,'Set SMARTMART_TEST_ANON_KEY and SMARTMART_TEST_SERVICE_ROLE_KEY in the terminal');
 async function request(path,{key=anon,token=key,method='GET',body}={}){
  const res=await fetch(url+path,{method,headers:{apikey:key,Authorization:`Bearer ${token}`,'Content-Type':'application/json'},body:body===undefined?undefined:JSON.stringify(body),signal:AbortSignal.timeout(15000)});
  const raw=await res.text();let data;try{data=JSON.parse(raw)}catch{data=raw}return {status:res.status,ok:res.ok,data};
 }
 const users=[];const password=randomUUID()+'aA1!';
 try{
  for(let i=0;i<2;i++){
   const email=`phase2-${randomUUID()}@example.invalid`;
   const created=await request('/auth/v1/admin/users',{key:admin,method:'POST',body:{email,password,email_confirm:true,user_metadata:{role:'superadmin',full_name:'Integration fixture'}}});
   assert.ok(created.ok,`Fixture creation HTTP ${created.status}`);const id=created.data.id||created.data.user?.id;assert.ok(id);users.push({id,email});
  }
  const login=await request('/auth/v1/token?grant_type=password',{method:'POST',body:{email:users[0].email,password}});assert.ok(login.ok,`Login HTTP ${login.status}`);const token=login.data.access_token;assert.ok(token);
  const access=await request('/rest/v1/rpc/current_access',{method:'POST',token,body:{}});assert.ok(access.ok);assert.equal(access.data.role,'customer');assert.equal(access.data.userId,users[0].id);
  const own=await request('/rest/v1/profiles?select=id',{token});assert.ok(own.ok);assert.deepEqual(own.data,[{id:users[0].id}]);
  const other=await request('/rest/v1/profiles?select=id&id=eq.'+users[1].id,{token});assert.ok(other.ok);assert.deepEqual(other.data,[]);
  const escalation=await request('/rest/v1/profiles?id=eq.'+users[0].id,{method:'PATCH',token,body:{is_active:false}});assert.ok(!escalation.ok,'Unsafe column write must be rejected');
  const costs=await request('/rest/v1/product_variants?select=purchase_cost_minor',{token});assert.ok(!costs.ok,'Cost column must be inaccessible');
  const logout=await request('/auth/v1/logout?scope=local',{method:'POST',token});assert.ok(logout.ok,`Logout HTTP ${logout.status}`);
 }finally{
  for(const user of users){const removed=await request('/auth/v1/admin/users/'+user.id,{key:admin,method:'DELETE'});if(!removed.ok)console.error(`Fixture cleanup failed for ${user.id}: HTTP ${removed.status}`);}
 }
});
