-- اختبارات الترحيل 57: رئيس الخدمات اللوجستية، ورئيس الوحدة، وموظف القسم، والمراجعة الداخلية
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
  ('r.logistics@test.ly', '{"full_name": "رئيس اللوجستية"}'),
  ('r.unithead@test.ly',  '{"full_name": "رئيس وحدة"}'),
  ('r.staff@test.ly',     '{"full_name": "موظف قسم"}'),
  ('r.lstaff@test.ly',    '{"full_name": "موظف لوجستي"}'),
  ('r.audit@test.ly',     '{"full_name": "المراجعة الداخلية"}')
on conflict (email) do nothing;

select pg_temp.check(exists (select 1 from public.departments where key = 'logistics' and not can_supervise), 'قسم الخدمات اللوجستية في القائمة ولا يشرف على عقود');

-- ---------------- إسناد الأدوار ----------------
select pg_temp.as_user('director.new@test.ly', 'aal2');
set role authenticated;
select public.set_user_access(pg_temp.uid('r.logistics@test.ly'), 'logistics_head', null, true);
select pg_temp.expect_error($q$select public.set_user_access(pg_temp.uid('r.unithead@test.ly'), 'unit_head', null, true)$q$, 'رئيس وحدة دون وحدة');
select public.set_user_unit(pg_temp.uid('r.unithead@test.ly'), 'quality_control', false);
select public.set_user_access(pg_temp.uid('r.unithead@test.ly'), 'unit_head', null, true);
select pg_temp.expect_error($q$select public.set_user_access(pg_temp.uid('r.staff@test.ly'), 'dept_staff', null, true)$q$, 'موظف قسم دون قسم');
select pg_temp.expect_error($q$select public.set_user_access(pg_temp.uid('r.staff@test.ly'), 'dept_head', 'logistics', true)$q$, 'رئيس قسم للخدمات اللوجستية بدور رئيس القسم العام');
select public.set_user_access(pg_temp.uid('r.staff@test.ly'), 'dept_staff', 'supervision', true);
select public.set_user_access(pg_temp.uid('r.lstaff@test.ly'), 'dept_staff', 'logistics', true);
select public.set_user_access(pg_temp.uid('r.audit@test.ly'), 'internal_audit', null, true);
select pg_temp.expect_error($q$select public.set_user_grants(pg_temp.uid('r.audit@test.ly'), array['swot'])$q$, 'صلاحيات دقيقة للمراجعة الداخلية');
select pg_temp.expect_error($q$select public.set_user_unit(pg_temp.uid('r.logistics@test.ly'), 'safety', false)$q$, 'وحدة لرئيس اللوجستية');
select pg_temp.expect_error($q$select public.set_user_unit(pg_temp.uid('r.unithead@test.ly'), null, false)$q$, 'إزالة وحدة رئيس الوحدة');
select public.set_user_grants(pg_temp.uid('r.staff@test.ly'), array['supervision:reports']);
reset role;

select pg_temp.check((select department = 'logistics' and unit is null from public.profiles where id = pg_temp.uid('r.logistics@test.ly')), 'رئيس اللوجستية في قسمه');
select pg_temp.check((select unit_head and unit = 'quality_control' and department = 'acceptance' from public.profiles where id = pg_temp.uid('r.unithead@test.ly')),
                     'رئيس الوحدة: رئيس وحدته وقسمه من وحدته');
select pg_temp.check((select department = 'supervision' from public.profiles where id = pg_temp.uid('r.staff@test.ly')), 'موظف القسم في قسمه');

-- ---------------- رئيس الخدمات اللوجستية ----------------
select pg_temp.as_user('r.logistics@test.ly');
set role authenticated;
select pg_temp.check(public.has_grant('stores:admin') and public.has_grant('stores:manager') and public.has_grant('stores:assets')
                     and public.has_grant('procurement:admin') and public.has_grant('procurement:buyer')
                     and public.has_grant('maintenance:admin') and public.has_grant('maintenance:manager'), 'رئيس اللوجستية: الصلاحيات السبع ضمناً');
select pg_temp.check(not public.has_grant('docs:boq') and not public.has_grant('swot'), 'رئيس اللوجستية: لا صلاحيات خارج قسمه');
select pg_temp.check(public.st_can_setup() and public.st_can_approve() and public.st_can_assets() and public.pr_can_admin()
                     and public.pr_can_review() and public.mt_can_admin(), 'رئيس اللوجستية: الإعدادات والاعتماد في الأقسام الأربعة');
select pg_temp.check('stores' = any (public.my_sections()) and 'procurement' = any (public.my_sections())
                     and not ('cycle' = any (public.my_sections())), 'رئيس اللوجستية: أقسامه في القائمة');
select pg_temp.check(not public.finance_can_view(), 'رئيس اللوجستية: لا يرى المالية');
reset role;

-- ---------------- رئيس الوحدة ----------------
select pg_temp.as_user('r.unithead@test.ly');
set role authenticated;
select pg_temp.check(public.unit_can_edit('quality_control') and public.unit_is_head('quality_control'), 'رئيس الوحدة يكتب في وحدته ويرأسها');
select pg_temp.check(not public.unit_can_edit('receiving') and 'receiving' = any (public.my_units()), 'ويطّلع على وحدة قسمه الأخرى دون كتابة');
select pg_temp.check(not ('heritage' = any (public.my_units())), 'ولا يرى وحدات الأقسام الأخرى');
select pg_temp.check('acceptance' = any (public.my_sections()), 'صفحات قسمه في القائمة');
reset role;

-- ---------------- موظف القسم ----------------
select pg_temp.as_user('r.staff@test.ly');
set role authenticated;
select pg_temp.check('supervision' = any (public.my_sections()), 'موظف القسم يرى قسمه');
select pg_temp.check(cardinality(public.my_supervised()) = 0 and cardinality(public.my_read_projects()) > 0, 'يقرأ عقود قسمه ولا يتولاها');
select pg_temp.check((select count(*) from public.projects) > 0 and not exists (select 1 from public.projects where not (id = any (public.my_read_projects()))),
                     'العقود الظاهرة له عقود قسمه');
select pg_temp.check(not public.can_edit_risks() and public.has_grant('supervision:reports'), 'لا يعدّل إلا بما منحه المدير');
select pg_temp.check(not public.finance_can_view(), 'موظف القسم لا يرى المالية');
reset role;

select pg_temp.as_user('r.lstaff@test.ly');
set role authenticated;
select pg_temp.check(public.st_sees_all() and public.mt_sees_all() and public.pr_sees_all(), 'موظف اللوجستية يطّلع على أقسامها الثلاثة');
select pg_temp.check(not public.st_can_setup() and not public.st_can_approve() and not public.pr_can_buy() and not public.mt_can_manage(),
                     'موظف اللوجستية لا يعدّل دون صلاحية دقيقة');
reset role;

-- ---------------- المراجعة الداخلية ----------------
select pg_temp.as_user('r.audit@test.ly');
set role authenticated;
select pg_temp.check(public.finance_can_view() and not public.finance_has('approve'), 'المراجعة: ترى المالية ولا تعتمد');
select pg_temp.check(not public.has_grant('stores:admin'), 'المراجعة: لا صلاحيات دقيقة');
select pg_temp.check((select count(*) from public.projects) > 0, 'المراجعة: ترى العقود بقيمها');
select pg_temp.check(not public.can_edit_risks() and not public.project_full_all() and cardinality(public.my_units()) = 0,
                     'المراجعة: لا تعديل في العقود ولا وحدات');
select pg_temp.check('cycle' = any (public.my_sections()) and not ('docs' = any (public.my_sections())), 'المراجعة: قسم العقود وحده من الأقسام الهندسية');
reset role;
\o /dev/null
select set_config('app.n_projects', (select count(*)::text from public.projects where merged_into is null), false);
select set_config('app.n_extracts', (select count(*)::text from public.contract_extracts), false);
select set_config('app.n_reports', (select count(*)::text from public.site_reports), false);
\o
select pg_temp.as_user('r.audit@test.ly');
set role authenticated;
select pg_temp.check((select count(*) from public.projects) = current_setting('app.n_projects')::bigint, 'المراجعة: كل العقود');
select pg_temp.check((select count(*) from public.contract_extracts) = current_setting('app.n_extracts')::bigint, 'المراجعة: كل المستخلصات');
select pg_temp.check((select count(*) from public.site_reports) = 0 or current_setting('app.n_reports')::bigint = 0, 'المراجعة: لا تقارير ميدانية');
select pg_temp.expect_error($q$select public.set_user_grants(pg_temp.uid('r.staff@test.ly'), '{}')$q$, 'المراجعة لا تدير المستخدمين');
reset role;
insert into public.user_grants (user_id, scope) values (pg_temp.uid('r.audit@test.ly'), 'stores:admin') on conflict do nothing;
select pg_temp.as_user('r.audit@test.ly');
set role authenticated;
select pg_temp.check(not public.has_grant('stores:admin'), 'المراجعة: صلاحية دقيقة مزروعة لا تعمل');
reset role;
delete from public.user_grants where user_id = pg_temp.uid('r.audit@test.ly');

-- تغيير الدور يسحب الصلاحيات الدقيقة من المراجعة ويصحح الوحدة
select pg_temp.as_user('director.new@test.ly', 'aal2');
set role authenticated;
select public.set_user_access(pg_temp.uid('r.staff@test.ly'), 'internal_audit', null, true);
reset role;
select pg_temp.check(not exists (select 1 from public.user_grants where user_id = pg_temp.uid('r.staff@test.ly')), 'تحويل الموظف إلى المراجعة يسحب صلاحياته الدقيقة');
select pg_temp.check((select department is null from public.profiles where id = pg_temp.uid('r.staff@test.ly')), 'والمراجعة بلا قسم');
