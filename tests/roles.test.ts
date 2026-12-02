import { describe,it,expect } from 'vitest';
import { canEnter,portalForRole,roleNames,type AccessSummary,type Portal } from '../src/types/roles';
describe('client portal routing (not a security boundary)',()=>{
 it.each(roleNames)('routes %s to exactly its portal',role=>{
  const portal=portalForRole(role);const a:AccessSummary={userId:'test',role,portal,permissions:[]};
  for(const p of ['customer','employee','superadmin'] as Portal[])expect(canEnter(a,p)).toBe(p===portal);
 });
 it('fails closed for missing or inconsistent access',()=>{
  expect(canEnter(null,'customer')).toBe(false);
  expect(canEnter({userId:'test',role:'customer',portal:'superadmin',permissions:[]},'superadmin')).toBe(false);
 });
});
