-- التراجع عن الترحيل 57: يعيد الدوال والسياسات كما كانت. قيم الأدوار الجديدة تبقى في النوع app_role (لا يُحذف منها)،
-- ومن أُسند إليه دور جديد يُوقف حسابه حتى يُسند إليه دور آخر.

set local app.trusted = 'on';
update public.profiles set active = false, role = null where role::text in ('logistics_head', 'unit_head', 'dept_staff', 'internal_audit');

CREATE OR REPLACE FUNCTION public.has_grant(p_scope text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.user_grants g join public.profiles me on me.id = g.user_id
                  where g.user_id = auth.uid() and g.scope = p_scope and me.active and me.role is not null
                    and me.role::text not in ('security_auditor', 'employee')
                    and (me.locked_until is null or me.locked_until <= now()))
$function$
;

CREATE OR REPLACE FUNCTION public.my_sections()
 RETURNS text[]
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  elsif r = 'planning_qa' then
    s := array['planning_qa'];
  elsif r = 'dept_head' then
    s := case me.department
           when 'technical'   then array['docs']
           when 'supervision' then array['supervision']
           when 'restoration' then array['heritage', 'supervision']
           when 'acceptance'  then array['acceptance']
           else '{}'::text[]
         end;
  end if;
  if r <> 'security_auditor' then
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
    s := s || array['maintenance', 'procurement'];
  end if;
  if public.can_audit() then
    s := s || 'security'::text;
  end if;
  s := s || array['chat', 'manual', 'print'];
  return array(select distinct x from unnest(s) x where x is not null order by x);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.my_units()
 RETURNS text[]
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  r  text := coalesce(public.my_role()::text, '');
  me public.profiles;
  u  text[] := '{}';
begin
  if r in ('', 'security_auditor', 'employee') then
    return '{}';
  end if;
  if r in ('director', 'office_staff') then
    return array(select key from public.org_units order by key);
  end if;
  select * into me from public.profiles where id = auth.uid();
  if me.unit is not null then
    u := u || me.unit;
  end if;
  if r = 'dept_head' then
    u := u || array(select key from public.org_units
                     where section = case me.department when 'restoration' then 'heritage' when 'acceptance' then 'acceptance'
                                                        when 'technical' then 'technical' else '-' end);
  elsif r = 'planning_qa' then
    u := u || array(select key from public.org_units where section = 'planning_qa');
  end if;
  u := u || array(select public.unit_kind_spec(substr(g.scope, 6)) ->> 'unit'
                    from public.user_grants g where g.user_id = me.id and g.scope like 'unit:%');
  return array(select distinct x from unnest(u) x where x is not null order by x);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.set_user_access(p_user uuid, p_role app_role, p_department text, p_active boolean, p_full_name text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  old_p public.profiles;
begin
  if not public.is_director() then
    raise exception 'إدارة المستخدمين من صلاحية مدير المكتب وحده' using errcode = '42501';
  end if;
  if p_user = auth.uid() then
    raise exception 'لا يمكن تعديل صلاحيات حساب المدير من التطبيق' using errcode = '42501';
  end if;
  if p_role = 'director' then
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
  if p_role = 'dept_head' and p_department is null then
    raise exception 'اختر القسم لرئيس القسم' using errcode = '22023';
  end if;

  perform set_config('app.trusted', 'on', true);
  update public.profiles
     set role = p_role,
         department = case when p_role = 'dept_head' then p_department else null end,
         active = coalesce(p_active, false),
         full_name = coalesce(nullif(btrim(p_full_name), ''), full_name),
         activated_at = case when coalesce(p_active, false) and not old_p.active then now() else activated_at end,
         activated_by = case when coalesce(p_active, false) and not old_p.active then auth.uid() else activated_by end
   where id = p_user;
  perform set_config('app.trusted', 'off', true);

  perform public.write_audit(
    case when coalesce(p_active, false) and not old_p.active then 'user.activate'
         when not coalesce(p_active, false) and old_p.active then 'user.deactivate'
         else 'user.update' end,
    null, null,
    jsonb_build_object('user_id', p_user, 'email', old_p.email,
      'role', jsonb_build_object('from', old_p.role, 'to', p_role),
      'department', jsonb_build_object('from', old_p.department, 'to', case when p_role = 'dept_head' then p_department end),
      'active', jsonb_build_object('from', old_p.active, 'to', coalesce(p_active, false))),
    coalesce(nullif(old_p.full_name, ''), old_p.email));

  if coalesce(p_active, false) and not old_p.active then
    perform public.notify_user(p_user, 'activated', 'تم تفعيل حسابك', 'يمكنك الآن استخدام المنظومة');
  end if;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.set_user_unit(p_user uuid, p_unit text, p_head boolean DEFAULT false)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  if v_unit is not null and not exists (select 1 from public.org_units where key = v_unit) then
    raise exception 'الوحدة غير موجودة' using errcode = '22023';
  end if;
  if old_p.unit is not distinct from v_unit and old_p.unit_head = v_head then
    return;
  end if;
  perform set_config('app.trusted', 'on', true);
  update public.profiles set unit = v_unit, unit_head = v_head where id = p_user;
  perform set_config('app.trusted', 'off', true);
  perform public.write_audit('user.unit', null, null,
    jsonb_build_object('user_id', p_user, 'email', old_p.email,
      'unit', jsonb_build_object('from', old_p.unit, 'to', v_unit),
      'from_name', (select name from public.org_units where key = old_p.unit),
      'to_name', (select name from public.org_units where key = v_unit),
      'head', jsonb_build_object('from', old_p.unit_head, 'to', v_head)),
    coalesce(nullif(old_p.full_name, ''), old_p.email));
end;
$function$
;

CREATE OR REPLACE FUNCTION public.st_sees_all()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.is_director() or public.has_grant('stores:manager') or public.has_grant('stores:admin')
      or public.has_grant('stores:audit')
$function$
;

CREATE OR REPLACE FUNCTION public.mt_sees_all()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.is_director() or public.has_grant('maintenance:manager') or public.has_grant('maintenance:admin')
      or public.has_grant('maintenance:audit')
$function$
;

CREATE OR REPLACE FUNCTION public.pr_sees_all()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.is_director() or public.has_grant('procurement:admin') or public.has_grant('procurement:buyer')
      or public.has_grant('procurement:audit') or public.has_grant('stores:manager')
$function$
;

CREATE OR REPLACE FUNCTION public.finance_can_view()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(public.my_role()::text in ('director', 'office_staff'), false)
      or exists (select 1 from public.finance_permissions where user_id = auth.uid())
$function$
;

CREATE OR REPLACE FUNCTION public.finance_history(p_project uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 300)
 RETURNS SETOF jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select to_jsonb(a)
    from public.audit_log a
   where public.is_member()
     and (p_project is null or a.project_id = p_project)
     and (a.action like 'finance.%'
          or a.action in ('contract.merge', 'contract.unmerge')
          or (a.action = 'project.update' and a.detail ?| array['contract_value', 'executed_value', 'payment_first',
                                                                'payment_second', 'payment_final', 'deductions'])
          or (a.action = 'setting.update' and a.detail ->> 'key' like 'finance.%'))
     and (public.can_audit()
          or (a.project_id is not null and (public.project_full_all() or a.project_id = any (public.my_supervised())))
          or (a.project_id is null and a.action = 'setting.update' and public.project_full_all()))
   order by a.at desc
   limit least(greatest(coalesce(p_limit, 300), 1), 2000)
$function$
;

CREATE OR REPLACE FUNCTION public.set_user_grants(p_user uuid, p_scopes text[])
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  u       public.profiles;
  v_new   text[] := array(select distinct btrim(x) from unnest(coalesce(p_scopes, '{}'::text[])) x where btrim(x) <> '' order by 1);
  v_old   text[];
  v_bad   text;
begin
  if not public.is_director() then
    raise exception 'منح الصلاحيات من صلاحية مدير المكتب وحده' using errcode = '42501';
  end if;
  if not public.writes_allowed() then
    raise exception 'المنظومة في وضع القراءة فقط' using errcode = '42501';
  end if;
  select * into u from public.profiles where id = p_user;
  if not found then
    raise exception 'المستخدم غير موجود' using errcode = 'P0002';
  end if;
  if u.role::text in ('director', 'security_auditor') then
    raise exception 'لا تُمنح صلاحيات دقيقة للمدير أو لمسؤول الأمن' using errcode = '22023';
  end if;
  if u.role::text = 'employee' and coalesce(array_length(v_new, 1), 0) > 0 then
    raise exception 'حساب الموظف للخدمة الذاتية وحدها؛ غيّر دوره أولاً لمنحه صلاحيات' using errcode = '22023';
  end if;
  if coalesce(array_length(v_new, 1), 0) > 80 then
    raise exception 'الحد الأعلى 80 صلاحية دقيقة للمستخدم' using errcode = '22023';
  end if;
  select x into v_bad from unnest(v_new) x where not public.grant_scope_ok(x) limit 1;
  if v_bad is not null then
    raise exception 'نطاق غير معروف: %', v_bad using errcode = '22023';
  end if;
  select coalesce(array_agg(scope order by scope), '{}') into v_old from public.user_grants where user_id = p_user;
  if v_old = v_new then
    return;
  end if;
  delete from public.user_grants where user_id = p_user and not (scope = any (v_new));
  insert into public.user_grants (user_id, scope, granted_by)
  select p_user, x, auth.uid() from unnest(v_new) x
  on conflict (user_id, scope) do nothing;
  perform public.write_audit('user.grants', null, null,
    jsonb_build_object('user_id', p_user, 'name', u.full_name,
                       'added', to_jsonb(array(select x from unnest(v_new) x where not (x = any (v_old)))),
                       'removed', to_jsonb(array(select x from unnest(v_old) x where not (x = any (v_new))))),
    coalesce(u.full_name, 'مستخدم'));
end;
$function$
;

create or replace function public.my_scope()
returns jsonb
language sql stable security definer set search_path = public
as $$
  select jsonb_build_object(
    'sections',   to_jsonb(public.my_sections()),
    'units',      to_jsonb(public.my_units()),
    'forms',      to_jsonb(public.my_forms()),
    'supervised', to_jsonb(public.my_supervised()),
    'full',       public.full_view(),
    'all_projects', public.project_full_all())
$$;

do $m$
declare
  r record;
begin
  for r in
    select tablename, policyname, qual from pg_policies
     where schemaname = 'public' and cmd = 'SELECT' and qual like '%my_read_projects()%'
  loop
    execute format('alter policy %I on public.%I using (%s)', r.policyname, r.tablename,
                   replace(r.qual, 'my_read_projects()', 'my_supervised()'));
  end loop;
  for r in
    select tablename, policyname, qual from pg_policies
     where schemaname = 'public' and cmd = 'SELECT' and qual like '%is_internal_audit()%'
  loop
    execute format('alter policy %I on public.%I using (%s)', r.policyname, r.tablename,
      regexp_replace(regexp_replace(r.qual,
        '\(\(merged_into IS NULL\) AND \( SELECT is_internal_audit\(\) AS is_internal_audit\)\) OR ', ''),
        '\( SELECT is_internal_audit\(\) AS is_internal_audit\) OR ', ''));
  end loop;
end $m$;

alter table public.profiles drop constraint if exists dept_staff_needs_department;
alter table public.profiles drop constraint if exists unit_head_needs_unit;
update public.profiles set department = null where department = 'logistics';
delete from public.departments where key = 'logistics';
drop function if exists public.my_read_projects();
drop function if exists public.is_internal_audit();
drop function if exists public.is_dept_staff_of(text);
drop function if exists public.unit_department(text);
drop function if exists public.logistics_scope(text);
