-- Run manually in the trusted Supabase SQL editor as database owner, NOT through the app.
-- Create a dedicated, email-confirmed Auth account first. Replace the zero UUID below.
-- Never paste credentials or service-role keys into this script.
begin;
do $$
declare target uuid := '00000000-0000-0000-0000-000000000000';
admin_role uuid;
begin
 perform pg_advisory_xact_lock(829401);
 if target='00000000-0000-0000-0000-000000000000' then raise exception 'Replace target with verified Auth user UUID'; end if;
 select id into strict admin_role from public.roles where name='superadmin';
 if exists(select 1 from public.user_roles where role_id=admin_role) then raise exception 'Initial superadmin already provisioned; use approved recovery procedure'; end if;
 if not exists(select 1 from auth.users u join public.profiles p on p.id=u.id where u.id=target and u.email_confirmed_at is not null and p.is_active) then raise exception 'Target must be an active, email-confirmed account'; end if;
 update public.user_roles set role_id=admin_role,assigned_by=null,created_at=now() where user_id=target and role_id=(select id from public.roles where name='customer');
 if not found then raise exception 'Target must currently have customer role'; end if;
 insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata) values(null,'bootstrap_superadmin','user',target::text,jsonb_build_object('source','trusted_database_operator'));
end $$;
commit;
