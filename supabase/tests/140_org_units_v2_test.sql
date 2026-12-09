-- اختبارات الترحيل 58: وحدتا الترميم، ووحدتا مكتب العقود، وانتقال المشتريات إلى مكتب العقود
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
  ('o.buyer@test.ly',   '{"full_name": "مشتريات"}'),
  ('o.prhead@test.ly',  '{"full_name": "رئيس المشتريات"}'),
  ('o.contracts@test.ly', '{"full_name": "مكتب العقود"}'),
  ('o.antiq@test.ly',   '{"full_name": "رئيس الآثار"}'),
  ('o.logist@test.ly',  '{"full_name": "اللوجستية"}')
on conflict (email) do nothing;

select pg_temp.check((select name = 'وحدة المباني التاريخية' from public.org_units where key = 'heritage'), 'وحدة المباني التاريخية باسمها الجديد');
select pg_temp.check((select count(*) = 2 from public.org_units where section = 'heritage'), 'قسم الترميم بوحدتين');
select pg_temp.check((select count(*) = 3 from public.org_units where section = 'planning_qa'), 'مكتب التخطيط بأقسامه الثلاثة');
select pg_temp.check(public.unit_kind_spec('antiquity_find') ->> 'parent' = 'antiquity_site', 'اللقى الأثرية تتبع موقعها');

select pg_temp.as_user('director.new@test.ly', 'aal2');
set role authenticated;
select public.set_user_unit(pg_temp.uid('o.buyer@test.ly'), 'contracts_procurement', false);
select public.set_user_access(pg_temp.uid('o.buyer@test.ly'), 'contracts', null, true);
select public.set_user_unit(pg_temp.uid('o.prhead@test.ly'), 'contracts_procurement', true);
select public.set_user_access(pg_temp.uid('o.prhead@test.ly'), 'contracts', null, true);
select public.set_user_access(pg_temp.uid('o.contracts@test.ly'), 'contracts', null, true);
select public.set_user_unit(pg_temp.uid('o.antiq@test.ly'), 'antiquities', false);
select public.set_user_access(pg_temp.uid('o.antiq@test.ly'), 'unit_head', null, true);
select public.set_user_access(pg_temp.uid('o.logist@test.ly'), 'logistics_head', null, true);
select pg_temp.expect_error($q$select public.set_user_unit(pg_temp.uid('o.antiq@test.ly'), 'extracts', true)$q$, 'رئيس وحدة بدوره في وحدة من مكتب العقود');
reset role;

select pg_temp.check((select department = 'restoration' from public.profiles where id = pg_temp.uid('o.antiq@test.ly')), 'رئيس وحدة الآثار في قسم الترميم');

select pg_temp.as_user('o.buyer@test.ly');
set role authenticated;
select pg_temp.check(public.pr_can_buy() and not public.pr_can_admin(), 'عضو قسم المشتريات: مسؤول المشتريات دون الإعدادات');
reset role;
select pg_temp.as_user('o.prhead@test.ly');
set role authenticated;
select pg_temp.check(public.pr_can_buy() and public.pr_can_admin(), 'رئيس قسم المشتريات: الإعدادات أيضاً');
reset role;
select pg_temp.as_user('o.contracts@test.ly');
set role authenticated;
select pg_temp.check(public.pr_sees_all() and not public.pr_can_buy(), 'مكتب العقود يطّلع على المشتريات كاملة، والتنفيذ لقسمها');
reset role;
select pg_temp.as_user('o.logist@test.ly');
set role authenticated;
select pg_temp.check(not public.pr_can_admin() and not public.pr_can_buy() and not public.has_grant('procurement:admin'), 'رئيس اللوجستية: المشتريات لم تعد له');
select pg_temp.check(public.st_can_setup() and public.mt_can_admin(), 'وبقيت له المخازن والصيانة');
reset role;
select pg_temp.as_user('r.lstaff@test.ly');
set role authenticated;
select pg_temp.check(not public.pr_sees_all() and public.st_sees_all(), 'موظف اللوجستية: المخازن دون المشتريات');
reset role;

select pg_temp.as_user('o.antiq@test.ly');
set role authenticated;
select pg_temp.check(public.unit_can_edit('antiquities') and public.unit_is_head('antiquities') and not public.unit_can_edit('heritage'),
                     'رئيس وحدة الآثار يكتب في وحدته وحدها');
select pg_temp.check('heritage' = any (public.my_units()) and 'heritage' = any (public.my_sections()), 'ويطّلع على وحدة المباني التاريخية');
reset role;
