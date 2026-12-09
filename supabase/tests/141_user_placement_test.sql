-- اختبارات الترحيل 59: الإسناد بالجهة والصفة
\set ON_ERROR_STOP 1
\set QUIET 1
\pset tuples_only on
\pset format unaligned

create or replace function pg_temp.as_user(p_email text, p_aal text default 'aal1') returns void language plpgsql security definer as $$
declare v uuid := (select id from auth.users where email = p_email);
begin
  perform set_config('request.jwt.claim.sub', coalesce(v::text, ''), false);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v, 'aal', p_aal, 'session_id', '00000000-0000-0000-0000-000000000001')::text, false);
end $$;
create or replace function pg_temp.uid(p_email text) returns uuid language sql security definer as $$ select id from auth.users where email = p_email $$;
create or replace function pg_temp.expect_error(p_sql text, p_label text) returns void language plpgsql as $$
begin
  begin execute p_sql; exception when others then raise notice 'PASS (رُفض كما يجب): % — %', p_label, sqlerrm; return; end;
  raise exception 'FAIL: كان يجب رفض: %', p_label;
end $$;
create or replace function pg_temp.check(p_ok boolean, p_label text) returns void language plpgsql as $$
begin
  if not coalesce(p_ok, false) then raise exception 'FAIL: %', p_label; end if;
  raise notice 'PASS: %', p_label;
end $$;

insert into auth.users (email, raw_user_meta_data) values
  ('p.plan@test.ly',   '{"full_name": "موظف التخطيط"}'),
  ('p.safety@test.ly', '{"full_name": "مدير السلامة"}'),
  ('p.cmgr@test.ly',   '{"full_name": "مدير مكتب العقود"}'),
  ('p.self@test.ly',   '{"full_name": "خدمة ذاتية"}')
on conflict (email) do nothing;

select pg_temp.as_user('director.new@test.ly', 'aal2');
set role authenticated;
-- موظف في قسم التخطيط (وحدة دون قسم)
select public.set_user_placement(pg_temp.uid('p.plan@test.ly'), 'dept_staff', null, 'planning', false, 'staff', true);
-- مدير مكتب السلامة = رئيس وحدته
select public.set_user_placement(pg_temp.uid('p.safety@test.ly'), 'unit_head', null, 'safety', true, 'manager', true);
-- مدير مكتب العقود
select public.set_user_placement(pg_temp.uid('p.cmgr@test.ly'), 'contracts', null, null, false, 'manager', true);
-- من خدمة ذاتية إلى رئيس وحدة في خطوة واحدة (كانت تتعثر بخطوتين)
select public.set_user_placement(pg_temp.uid('p.self@test.ly'), 'employee', null, 'heritage', true, 'staff', true);
select public.set_user_placement(pg_temp.uid('p.self@test.ly'), 'unit_head', null, 'antiquities', true, 'head', true);
select pg_temp.expect_error($q$select public.set_user_placement(pg_temp.uid('p.plan@test.ly'), 'dept_staff', null, null, false, 'staff', true)$q$, 'موظف قسم دون قسم ولا وحدة');
select pg_temp.expect_error($q$select public.set_user_placement(pg_temp.uid('p.plan@test.ly'), 'unit_head', null, 'extracts', true, 'head', true)$q$, 'رئيس وحدة في مكتب العقود بدور رئيس الوحدة');
select pg_temp.expect_error($q$select public.set_user_placement(pg_temp.uid('p.plan@test.ly'), 'dept_staff', null, 'planning', false, 'boss', true)$q$, 'صفة غير معروفة');
reset role;
select pg_temp.as_user('p.plan@test.ly');
set role authenticated;
select pg_temp.expect_error($q$select public.set_user_placement(pg_temp.uid('p.cmgr@test.ly'), 'contracts', null, null, false, 'staff', true)$q$, 'الإسناد للمدير وحده');
reset role;

select pg_temp.check((select department is null and unit = 'planning' and not unit_head and title = 'staff' from public.profiles where id = pg_temp.uid('p.plan@test.ly')),
                     'موظف التخطيط في وحدته دون قسم');
select pg_temp.check((select unit_head and title = 'manager' from public.profiles where id = pg_temp.uid('p.safety@test.ly')), 'مدير مكتب السلامة رئيس وحدته');
select pg_temp.check((select role::text = 'contracts' and title = 'manager' and unit is null from public.profiles where id = pg_temp.uid('p.cmgr@test.ly')), 'مدير مكتب العقود بصفته');
select pg_temp.check((select unit = 'antiquities' and unit_head and department = 'restoration' from public.profiles where id = pg_temp.uid('p.self@test.ly')),
                     'خدمة ذاتية إلى رئيس وحدة الآثار في خطوة');
select pg_temp.check((select (detail -> 'title' ->> 'to') = 'head' from public.audit_log where action = 'user.update'
                       and detail ->> 'user_id' = pg_temp.uid('p.self@test.ly')::text order by id desc limit 1), 'الصفة في سجل التدقيق');

select pg_temp.as_user('p.plan@test.ly');
set role authenticated;
select pg_temp.check(public.unit_can_edit('planning') and not public.unit_can_edit('quality_assurance') and 'planning_qa' = any (public.my_sections()),
                     'موظف التخطيط يكتب في وحدته ويرى مكتبه');
reset role;
