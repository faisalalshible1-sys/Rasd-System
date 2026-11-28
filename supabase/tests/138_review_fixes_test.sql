-- اختبارات الترحيل 56: «اليوم» بتوقيت طرابلس، والدوال الداخلية، وقائمة المستخلصات القابلة للصرف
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

-- لا دالة ولا قيمة افتراضية تقارن بتوقيت الخادم
select pg_temp.check((select count(*) = 0 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosrc ~* '\mcurrent_date\M'
                       and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')), 'لا دالة تستعمل current_date');
select pg_temp.check((select count(*) = 0 from information_schema.columns where table_schema = 'public' and column_default ~* 'current_date'), 'لا قيمة افتراضية بـ current_date');
select pg_temp.check(public.ly_today() = (now() at time zone 'Africa/Tripoli')::date, 'اليوم بتوقيت طرابلس');
select pg_temp.check((select count(*) >= 4 from pg_proc where pronamespace = 'public'::regnamespace
                       and proname in ('pm_milestone_status', 'st_asset_dispose_request', 'st_custody_in', 'st_custody_out')
                       and prosrc like '%public.ly_today()%'), 'دوال فحص «لا في المستقبل» تستعمل تاريخ طرابلس');

-- الدوال الداخلية مغلقة على الواجهة
do $t$
declare f text;
begin
  foreach f in array array['public.chat_sys(uuid, text)', 'public.sec_last_seen(uuid)', 'public.chat_cfg(text, jsonb)',
      'public.chat_audience_ok(jsonb)', 'public.chat_clean_audience(jsonb)', 'public.audit_row_hash(public.audit_log, text)',
      'public.sec_rate_hit(text, integer, integer)'] loop
    if has_function_privilege('authenticated', f, 'execute') then raise exception 'FAIL: الواجهة ما زالت تنفّذ %', f; end if;
  end loop;
  raise notice 'PASS: الدوال الداخلية السبع مغلقة على الواجهة';
end $t$;
select pg_temp.as_user('k.staff@test.ly');
set role authenticated;
select pg_temp.expect_error($q$select public.chat_sys(gen_random_uuid(), 'رسالة مزيفة')$q$, 'رسالة نظام مزيفة من مستخدم');
select pg_temp.expect_error($q$select public.sec_last_seen(gen_random_uuid())$q$, 'آخر ظهور مستخدم آخر');
reset role;

-- المحادثات ما زالت تكتب رسائل النظام عبر دوالها (بصلاحية المالك)
select pg_temp.as_user('director.new@test.ly', 'aal2');
set role authenticated;
select pg_temp.check(public.chat_create_group('مجموعة اختبار 56', array[pg_temp.uid('k.staff@test.ly')], '') is not null,
                     'إنشاء مجموعة يكتب رسالة النظام كما كان');
reset role;

-- المستخلصات القابلة للصرف: لصاحب الصلاحية المالية وإن لم يرَ العقود
select pg_temp.as_user('director.new@test.ly', 'aal2');
set role authenticated;
select public.finance_perm_set(pg_temp.uid('pending@test.ly'), 'view', true);
select pg_temp.check((select count(*) > 0 from public.fin_disb_extracts()), 'المدير يرى المستخلصات القابلة للصرف');
reset role;
select pg_temp.as_user('pending@test.ly');
set role authenticated;
select pg_temp.check((select count(*) = 0 from public.contract_extracts), 'صاحب الاطّلاع المالي لا يقرأ جدول المستخلصات مباشرة');
select pg_temp.check((select count(*) > 0 and bool_and(project_label <> '') from public.fin_disb_extracts()), 'ويرى المستخلصات القابلة للصرف بأسماء عقودها');
reset role;
select pg_temp.as_user('director.new@test.ly', 'aal2');
set role authenticated;
select public.finance_perm_set(pg_temp.uid('pending@test.ly'), 'view', false);
reset role;
select pg_temp.as_user('pending@test.ly');
set role authenticated;
select pg_temp.check((select count(*) = 0 from public.fin_disb_extracts()), 'من لا صلاحية مالية له لا يرى شيئاً');
reset role;
