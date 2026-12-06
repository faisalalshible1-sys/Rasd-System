-- الإصدار 3.7.0 — الترحيل 57: أدوار جديدة.
--
-- 1) رئيس قسم الخدمات اللوجستية (logistics_head): صلاحيات كاملة في المخازن والعهد والأصول والمشتريات والصيانة،
--    ومنها الإعدادات، دون أن يحتاج صلاحيات دقيقة: يُعامل كأن له stores:admin وstores:manager وstores:assets
--    وprocurement:admin وprocurement:buyer وmaintenance:admin وmaintenance:manager.
-- 2) رئيس وحدة (unit_head): يُربط بوحدة، فيكتب في سجلاتها ويحذف (رئيس الوحدة)، ويطّلع على وحدات قسمه وصفحات قسمه
--    وعقوده دون تعديلها. قسمه يُستنتج من وحدته.
-- 3) موظف قسم (dept_staff): يُربط بقسم، فيطّلع على صفحات قسمه وعقوده ووحداته، ولا يعدّل إلا بالصلاحيات الدقيقة
--    التي يختارها له المدير.
-- 4) مدير مكتب المراجعة الداخلية (internal_audit): اطلاع على كل ما هو مالي دون أي تعديل: المالية والمرتبات
--    والضمانات والحسابات والمحاسبة والصرف والميزانية، والعقود بقيمها ومستخلصاتها ودفعاتها وأوامر تغييرها،
--    وسجل التعديلات المالية. لا تُمنح له صلاحيات دقيقة.
-- 5) قسم «الخدمات اللوجستية» في قائمة الأقسام (لا يشرف على عقود) لربط موظفيه.
--
-- قراءة عقود القسم صارت بدالة my_read_projects() (عقود رئيس القسم وموظف القسم ورئيس الوحدة)، والتعديل
-- بقي على my_supervised() لرئيس القسم وحده. لا تُمسّ بيانات. يعمل الملف مرتين دون ضرر.

alter type public.app_role add value if not exists 'logistics_head';
alter type public.app_role add value if not exists 'unit_head';
alter type public.app_role add value if not exists 'dept_staff';
alter type public.app_role add value if not exists 'internal_audit';

insert into public.departments (key, name, can_supervise, sort) values ('logistics', 'الخدمات اللوجستية', false, 5)
on conflict (key) do nothing;

alter table public.profiles drop constraint if exists dept_staff_needs_department;
alter table public.profiles add constraint dept_staff_needs_department
  check (role::text is distinct from 'dept_staff' or department is not null);
alter table public.profiles drop constraint if exists unit_head_needs_unit;
alter table public.profiles add constraint unit_head_needs_unit
  check (role::text is distinct from 'unit_head' or (unit is not null and unit_head));

-- ---------------------------------------------------------------------
-- 1. أدوات الأدوار
-- ---------------------------------------------------------------------
create or replace function public.is_internal_audit()
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (select 1 from public.profiles
                  where id = auth.uid() and active and role::text = 'internal_audit'
                    and (locked_until is null or locked_until <= now()))
     and public.mfa_ok()
$$;

-- موظف قسم بعينه (للاطلاع على صفحات القسم)
create or replace function public.is_dept_staff_of(p_dept text)
returns boolean
language sql stable security definer set search_path = public
as $$
  select coalesce(public.my_role()::text, '') = 'dept_staff'
     and exists (select 1 from public.profiles where id = auth.uid() and department = p_dept)
$$;

-- القسم الذي تتبعه الوحدة (لرئيس الوحدة)
create or replace function public.unit_department(p_unit text)
returns text
language sql stable security definer set search_path = public
as $$
  select case u.section when 'heritage' then 'restoration' when 'acceptance' then 'acceptance'
                        when 'technical' then 'technical' end
    from public.org_units u where u.key = p_unit
$$;

-- الصلاحيات الضمنية لرئيس قسم الخدمات اللوجستية
create or replace function public.logistics_scope(p_scope text)
returns boolean
language sql immutable set search_path = public
as $$
  select p_scope in ('stores:admin', 'stores:manager', 'stores:assets', 'procurement:admin', 'procurement:buyer',
                     'maintenance:admin', 'maintenance:manager')
$$;

create or replace function public.has_grant(p_scope text)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (select 1 from public.profiles me
                  where me.id = auth.uid() and me.active and me.role is not null
                    and me.role::text not in ('security_auditor', 'employee', 'internal_audit')
                    and (me.locked_until is null or me.locked_until <= now())
                    and ((me.role::text = 'logistics_head' and public.logistics_scope(p_scope))
                         or exists (select 1 from public.user_grants g where g.user_id = me.id and g.scope = p_scope)))
$$;

-- عقود يطّلع عليها القسم (رئيسه وموظفوه ورؤساء وحداته). التعديل بقي على my_supervised() لرئيس القسم.
create or replace function public.my_read_projects()
returns uuid[]
language sql stable security definer set search_path = public
as $$
  select coalesce(array_agg(p.id order by p.id), '{}'::uuid[])
    from public.projects p
    join public.profiles me on me.id = auth.uid()
    join public.departments d on d.key = p.department and d.can_supervise
   where coalesce(public.my_role()::text, '') in ('dept_head', 'dept_staff', 'unit_head')
     and me.department is not null and me.department = p.department
$$;

-- ---------------------------------------------------------------------
-- 2. الأقسام والوحدات الظاهرة
-- ---------------------------------------------------------------------
create or replace function public.my_sections()
returns text[]
language plpgsql stable security definer set search_path = public
as $$
declare
  r  text := coalesce(public.my_role()::text, '');
  me public.profiles;
  s  text[] := '{}';
  g  text;
begin
  if r = '' then
    return '{}';
  end if;
  if r = 'employee' then
    return array['maintenance', 'manual', 'procurement', 'stores'];
  end if;
  select * into me from public.profiles where id = auth.uid();
  if r in ('director', 'office_staff') then
    s := array['cycle', 'risks', 'swot', 'docs', 'supervision', 'heritage', 'planning_qa', 'safety', 'acceptance'];
    if r = 'director' then
      s := s || 'stores'::text;
    end if;
  elsif r = 'contracts' then
    s := array['cycle'];
  elsif r = 'internal_audit' then
    s := array['cycle'];
  elsif r = 'logistics_head' then
    s := array['stores'];
  elsif r = 'planning_qa' then
    s := array['planning_qa'];
  elsif r in ('dept_head', 'dept_staff', 'unit_head') then
    s := case me.department
           when 'technical'   then array['docs']
           when 'supervision' then array['supervision']
           when 'restoration' then array['heritage', 'supervision']
           when 'acceptance'  then array['acceptance']
           when 'logistics'   then array['stores']
           else '{}'::text[]
         end;
  end if;
  if r not in ('security_auditor', 'internal_audit') then
    s := s || array(select public.unit_app_section(x) from unnest(public.my_units()) x);
    for g in select scope from public.user_grants where user_id = me.id loop
      s := s || case
                  when g like 'docs:%' or g = 'pm:plan' then 'docs'
                  when g in ('supervision:reports', 'pm:track') then 'supervision'
                  when g = 'swot' then 'swot'
                  when g like 'stores:%' then 'stores'
                  else null
                end;
    end loop;
  end if;
  if r <> 'security_auditor' then
    s := s || array['maintenance', 'procurement'];
  end if;
  if public.can_audit() then
    s := s || 'security'::text;
  end if;
  s := s || array['chat', 'manual', 'print'];
  return array(select distinct x from unnest(s) x where x is not null order by x);
end;
$$;

create or replace function public.my_units()
returns text[]
language plpgsql stable security definer set search_path = public
as $$
declare
  r  text := coalesce(public.my_role()::text, '');
  me public.profiles;
  u  text[] := '{}';
begin
  if r in ('', 'security_auditor', 'employee', 'internal_audit') then
    return '{}';
  end if;
  if r in ('director', 'office_staff') then
    return array(select key from public.org_units order by key);
  end if;
  select * into me from public.profiles where id = auth.uid();
  if me.unit is not null then
    u := u || me.unit;
  end if;
  if r in ('dept_head', 'dept_staff') then
    u := u || array(select key from public.org_units
                     where section = case me.department when 'restoration' then 'heritage' when 'acceptance' then 'acceptance'
                                                        when 'technical' then 'technical' else '-' end);
  elsif r = 'unit_head' then
    -- وحدات قسمه كلها اطلاعاً (يكتب في وحدته وحدها)
    u := u || array(select o.key from public.org_units o join public.org_units mine on mine.key = me.unit
                     where o.section = mine.section);
  elsif r = 'planning_qa' then
    u := u || array(select key from public.org_units where section = 'planning_qa');
  end if;
  u := u || array(select public.unit_kind_spec(substr(g.scope, 6)) ->> 'unit'
                    from public.user_grants g where g.user_id = me.id and g.scope like 'unit:%');
  return array(select distinct x from unnest(u) x where x is not null order by x);
end;
$$;

-- ما يعرضه التطبيق: «supervised» صارت العقود التي يطّلع عليها القسم (للعرض وحده؛ القاعدة تتحقق من التعديل)
create or replace function public.my_scope()
returns jsonb
language sql stable security definer set search_path = public
as $$
  select jsonb_build_object(
    'sections',   to_jsonb(public.my_sections()),
    'units',      to_jsonb(public.my_units()),
    'forms',      to_jsonb(public.my_forms()),
    'supervised', to_jsonb(public.my_read_projects()),
    'full',       public.full_view(),
    'all_projects', public.project_full_all())
$$;

-- ---------------------------------------------------------------------
-- 3. الخدمات اللوجستية: موظفو القسم يطّلعون على أقسامه الثلاثة
-- ---------------------------------------------------------------------
create or replace function public.st_sees_all()
returns boolean
language sql stable security definer set search_path = public
as $$
  select public.is_director() or public.has_grant('stores:manager') or public.has_grant('stores:admin')
      or public.has_grant('stores:audit') or public.is_dept_staff_of('logistics')
$$;

create or replace function public.mt_sees_all()
returns boolean
language sql stable security definer set search_path = public
as $$
  select public.is_director() or public.has_grant('maintenance:manager') or public.has_grant('maintenance:admin')
      or public.has_grant('maintenance:audit') or public.is_dept_staff_of('logistics')
$$;

create or replace function public.pr_sees_all()
returns boolean
language sql stable security definer set search_path = public
as $$
  select public.is_director() or public.has_grant('procurement:admin') or public.has_grant('procurement:buyer')
      or public.has_grant('procurement:audit') or public.has_grant('stores:manager') or public.is_dept_staff_of('logistics')
$$;

-- ---------------------------------------------------------------------
-- 4. المراجعة الداخلية: اطلاع على كل ما هو مالي
-- ---------------------------------------------------------------------
create or replace function public.finance_can_view()
returns boolean
language sql stable security definer set search_path = public
as $$
  select coalesce(public.my_role()::text in ('director', 'office_staff', 'internal_audit'), false)
      or exists (select 1 from public.finance_permissions where user_id = auth.uid())
$$;

create or replace function public.finance_history(p_project uuid default null, p_limit integer default 300)
returns setof jsonb
language sql stable security definer set search_path = public
as $$
  select to_jsonb(a)
    from public.audit_log a
   where public.is_member()
     and (p_project is null or a.project_id = p_project)
     and (a.action like 'finance.%'
          or a.action in ('contract.merge', 'contract.unmerge')
          or (a.action = 'project.update' and a.detail ?| array['contract_value', 'executed_value', 'payment_first',
                                                                'payment_second', 'payment_final', 'deductions'])
          or (a.action = 'setting.update' and a.detail ->> 'key' like 'finance.%'))
     and (public.can_audit() or public.is_internal_audit()
          or (a.project_id is not null and (public.project_full_all() or a.project_id = any (public.my_supervised())))
          or (a.project_id is null and a.action = 'setting.update' and public.project_full_all()))
   order by a.at desc
   limit least(greatest(coalesce(p_limit, 300), 1), 2000)
$$;

-- سياسات القراءة: عقود القسم بـ my_read_projects()، والجداول المالية للمراجعة الداخلية
do $m$
declare
  r record;
  q text;
begin
  for r in
    select tablename, policyname, qual from pg_policies
     where schemaname = 'public' and cmd = 'SELECT' and qual like '%my_supervised()%'
  loop
    execute format('alter policy %I on public.%I using (%s)', r.policyname, r.tablename,
                   replace(r.qual, 'my_supervised()', 'my_read_projects()'));
  end loop;
  for r in
    select tablename, policyname, qual from pg_policies
     where schemaname = 'public' and cmd = 'SELECT'
       and (tablename, policyname) in (('projects', 'projects_read'), ('contract_extracts', 'contract_extracts_read'),
                                       ('extract_payments', 'extract_payments_read'),
                                       ('contract_variations', 'contract_variations_read'),
                                       ('budget_lines', 'budget_lines_read'), ('budget_commitments', 'budget_commitments_read'))
       and qual not like '%is_internal_audit()%'
  loop
    q := case when r.tablename = 'projects'
              then '((merged_into is null) and (select public.is_internal_audit())) or (' || r.qual || ')'
              else '(select public.is_internal_audit()) or (' || r.qual || ')' end;
    execute format('alter policy %I on public.%I using (%s)', r.policyname, r.tablename, q);
  end loop;
end $m$;

-- ---------------------------------------------------------------------
-- 5. إدارة المستخدمين
-- ---------------------------------------------------------------------
create or replace function public.set_user_access(p_user uuid, p_role public.app_role, p_department text, p_active boolean,
                                                  p_full_name text default null)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  old_p  public.profiles;
  v_role text := p_role::text;
  v_dept text;
begin
  if not public.is_director() then
    raise exception 'إدارة المستخدمين من صلاحية مدير المكتب وحده' using errcode = '42501';
  end if;
  if p_user = auth.uid() then
    raise exception 'لا يمكن تعديل صلاحيات حساب المدير من التطبيق' using errcode = '42501';
  end if;
  if v_role = 'director' then
    raise exception 'دور مدير المكتب لا يُمنح من التطبيق' using errcode = '42501';
  end if;
  select * into old_p from public.profiles where id = p_user for update;
  if not found then
    raise exception 'المستخدم غير موجود' using errcode = '22023';
  end if;
  if old_p.role = 'director' then
    raise exception 'لا يمكن تعديل حساب المدير' using errcode = '42501';
  end if;
  if p_active and p_role is null then
    raise exception 'اختر الدور قبل التفعيل' using errcode = '22023';
  end if;
  if v_role in ('dept_head', 'dept_staff') and p_department is null then
    raise exception 'اختر القسم' using errcode = '22023';
  end if;
  if v_role in ('dept_head', 'dept_staff') and not exists (select 1 from public.departments where key = p_department) then
    raise exception 'القسم غير موجود' using errcode = '22023';
  end if;
  if v_role = 'dept_head' and p_department = 'logistics' then
    raise exception 'لقسم الخدمات اللوجستية دوره الخاص: «رئيس قسم الخدمات اللوجستية»' using errcode = '22023';
  end if;
  if v_role = 'unit_head' and old_p.unit is null then
    raise exception 'اختر الوحدة لرئيس الوحدة' using errcode = '22023';
  end if;
  v_dept := case when v_role in ('dept_head', 'dept_staff') then p_department
                 when v_role = 'unit_head' then public.unit_department(old_p.unit)
                 when v_role = 'logistics_head' then 'logistics' end;

  perform set_config('app.trusted', 'on', true);
  update public.profiles
     set role = p_role,
         department = v_dept,
         unit = case when v_role in ('security_auditor', 'employee', 'internal_audit', 'logistics_head') then null else unit end,
         unit_head = case when v_role = 'unit_head' then true
                          when v_role in ('security_auditor', 'employee', 'internal_audit', 'logistics_head') then false
                          else unit_head end,
         active = coalesce(p_active, false),
         full_name = coalesce(nullif(btrim(p_full_name), ''), full_name),
         activated_at = case when coalesce(p_active, false) and not old_p.active then now() else activated_at end,
         activated_by = case when coalesce(p_active, false) and not old_p.active then auth.uid() else activated_by end
   where id = p_user;
  -- الأدوار التي لا تعمل بالصلاحيات الدقيقة تُسحب منها
  if v_role in ('internal_audit', 'security_auditor', 'employee') then
    delete from public.user_grants where user_id = p_user;
  end if;
  perform set_config('app.trusted', 'off', true);

  perform public.write_audit(
    case when coalesce(p_active, false) and not old_p.active then 'user.activate'
         when not coalesce(p_active, false) and old_p.active then 'user.deactivate'
         else 'user.update' end,
    null, null,
    jsonb_build_object('user_id', p_user, 'email', old_p.email,
      'role', jsonb_build_object('from', old_p.role, 'to', p_role),
      'department', jsonb_build_object('from', old_p.department, 'to', v_dept),
      'active', jsonb_build_object('from', old_p.active, 'to', coalesce(p_active, false))),
    coalesce(nullif(old_p.full_name, ''), old_p.email));

  if coalesce(p_active, false) and not old_p.active then
    perform public.notify_user(p_user, 'activated', 'تم تفعيل حسابك', 'يمكنك الآن استخدام المنظومة');
  end if;
end;
$$;

create or replace function public.set_user_unit(p_user uuid, p_unit text, p_head boolean default false)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  old_p  public.profiles;
  v_unit text := nullif(btrim(coalesce(p_unit, '')), '');
  v_head boolean := v_unit is not null and coalesce(p_head, false);
begin
  if not public.is_director() then
    raise exception 'إسناد المستخدمين إلى الوحدات من صلاحية مدير المكتب وحده' using errcode = '42501';
  end if;
  if not public.writes_allowed() then
    raise exception 'المنظومة في وضع القراءة فقط' using errcode = '42501';
  end if;
  select * into old_p from public.profiles where id = p_user for update;
  if not found then
    raise exception 'المستخدم غير موجود' using errcode = '22023';
  end if;
  if old_p.role = 'director' then
    raise exception 'حساب المدير لا يُسند إلى وحدة' using errcode = '22023';
  end if;
  if old_p.role::text in ('security_auditor', 'employee', 'internal_audit', 'logistics_head') and v_unit is not null then
    raise exception 'هذا الدور لا يُسند إلى وحدة' using errcode = '22023';
  end if;
  if v_unit is not null and not exists (select 1 from public.org_units where key = v_unit) then
    raise exception 'الوحدة غير موجودة' using errcode = '22023';
  end if;
  if old_p.role::text = 'unit_head' then
    if v_unit is null then
      raise exception 'رئيس الوحدة لا بد له من وحدة؛ غيّر دوره أولاً' using errcode = '22023';
    end if;
    v_head := true;
  end if;
  if old_p.unit is not distinct from v_unit and old_p.unit_head = v_head then
    return;
  end if;
  perform set_config('app.trusted', 'on', true);
  update public.profiles
     set unit = v_unit, unit_head = v_head,
         department = case when old_p.role::text = 'unit_head' then public.unit_department(v_unit) else department end
   where id = p_user;
  perform set_config('app.trusted', 'off', true);
  perform public.write_audit('user.unit', null, null,
    jsonb_build_object('user_id', p_user, 'email', old_p.email,
      'unit', jsonb_build_object('from', old_p.unit, 'to', v_unit),
      'from_name', (select name from public.org_units where key = old_p.unit),
      'to_name', (select name from public.org_units where key = v_unit),
      'head', jsonb_build_object('from', old_p.unit_head, 'to', v_head)),
    coalesce(nullif(old_p.full_name, ''), old_p.email));
end;
$$;

-- لا تُمنح الصلاحيات الدقيقة للمراجعة الداخلية (اطلاع فقط)
do $m$
declare
  v_def text;
begin
  select pg_get_functiondef('public.set_user_grants(uuid, text[])'::regprocedure) into v_def;
  if v_def not like '%internal_audit%' then
    v_def := replace(v_def, E'  if u.role::text = ''employee'' and coalesce',
      E'  if u.role::text = ''internal_audit'' and coalesce(array_length(v_new, 1), 0) > 0 then\n'
      || E'    raise exception ''المراجعة الداخلية اطلاع فقط، ولا تُمنح صلاحيات دقيقة'' using errcode = ''22023'';\n'
      || E'  end if;\n  if u.role::text = ''employee'' and coalesce');
    execute v_def;
  end if;
end $m$;

revoke execute on function public.is_internal_audit(), public.is_dept_staff_of(text), public.unit_department(text),
  public.logistics_scope(text), public.my_read_projects() from public, anon;
grant execute on function public.is_internal_audit(), public.is_dept_staff_of(text), public.unit_department(text),
  public.logistics_scope(text), public.my_read_projects() to authenticated, service_role;
