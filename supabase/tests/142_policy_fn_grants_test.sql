-- اختبارات الترحيل 60: كل دالة تستدعيها سياسة أمان قابلة للتنفيذ لمن تُطبَّق عليه السياسة
\set ON_ERROR_STOP 1
\set QUIET 1
\pset tuples_only on
\pset format unaligned

create or replace function pg_temp.check(p_ok boolean, p_label text) returns void language plpgsql as $$
begin
  if not coalesce(p_ok, false) then raise exception 'FAIL: %', p_label; end if;
  raise notice 'PASS: %', p_label;
end $$;

-- 1) لا سياسة تستدعي دالة محجوبة عن authenticated
select pg_temp.check(not exists (
  select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  join pg_policies pol on pol.schemaname = 'public'
   and coalesce(pol.qual, '') || ' ' || coalesce(pol.with_check, '') ~ ('\m' || p.proname || '\(')
  where n.nspname = 'public' and not has_function_privilege('authenticated', p.oid, 'execute')
), 'لا سياسة تستدعي دالة محجوبة عن المستخدمين');

-- 2) المدير يقرأ المهندسين المكلّفين وأعمال العقد فعلياً
\o /dev/null
select set_config('request.jwt.claims',
  jsonb_build_object('sub', (select id from public.profiles where role = 'director' limit 1), 'aal', 'aal2',
                     'session_id', '00000000-0000-0000-0000-000000000001')::text, false);
select set_config('request.jwt.claim.sub', (select id::text from public.profiles where role = 'director' limit 1), false);
set role authenticated;
select count(*) >= 0 from public.contract_engineers;
select count(*) >= 0 from public.contract_works;
reset role;
\o
select pg_temp.check(true, 'قراءة contract_engineers وcontract_works بدور authenticated دون رفض');
