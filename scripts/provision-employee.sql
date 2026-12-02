-- Manual trusted database-owner operation for Phase 2 testing. Not a public API.
-- Create a dedicated, confirmed Auth account, then replace the UUID, code, and job role.
begin;
do $$
declare
 target uuid := '00000000-0000-0000-0000-000000000000';
 wanted_role text := 'inventory_staff';
 employee_code_value text := 'REPLACE-ME';
 wanted_id uuid;
begin
 if target='00000000-0000-0000-0000-000000000000' or employee_code_value='REPLACE-ME' then raise exception 'Set target and unique employee code'; end if;
 if wanted_role not in ('store_manager','inventory_staff','order_staff','delivery_staff','cashier_support') then raise exception 'Unsupported employee role'; end if;
 select id into strict wanted_id from public.roles where name=wanted_role and portal='employee';
 if not exists(select 1 from auth.users u join public.profiles p on p.id=u.id where u.id=target and u.email_confirmed_at is not null and p.is_active) then raise exception 'Target must be an active, email-confirmed account'; end if;
 update public.user_roles set role_id=wanted_id,assigned_by=null,created_at=now() where user_id=target and role_id=(select id from public.roles where name='customer');
 if not found then raise exception 'Target must currently have customer role'; end if;
 insert into public.employee_profiles(user_id,employee_code,department,job_title) values(target,employee_code_value,'Store',wanted_role);
 insert into public.audit_logs(action,entity_type,entity_id,metadata) values('provision_employee','user',target::text,jsonb_build_object('source','trusted_database_operator','role',wanted_role));
end $$;
commit;
