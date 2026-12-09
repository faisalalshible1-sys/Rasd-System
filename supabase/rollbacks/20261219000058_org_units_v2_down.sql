-- التراجع عن الترحيل 58: يعيد الدوال كما كانت، والمشتريات إلى الخدمات اللوجستية، ويحذف الوحدات الثلاث الجديدة
-- (يُخرج أعضاءها منها، ويحذف سجلات وحدة الآثار إن وُجدت) ويعيد اسم وحدة الترميم.

set local app.trusted = 'on';
CREATE OR REPLACE FUNCTION public.unit_kind_spec(p_kind text)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select case p_kind
    when 'heritage_building' then jsonb_build_object('unit', 'heritage',
      'statuses', array['registered', 'under_study', 'under_restoration', 'restored'], 'closed', array['restored'],
      'levels', array['good', 'fair', 'poor', 'critical'], 'parent', null, 'parent_required', false, 'project_required', false)
    when 'heritage_assessment' then jsonb_build_object('unit', 'heritage',
      'statuses', array['draft', 'final'], 'closed', array['final'],
      'levels', array['good', 'fair', 'poor', 'critical'], 'parent', 'heritage_building', 'parent_required', true, 'project_required', false)
    when 'plan' then jsonb_build_object('unit', 'planning',
      'statuses', array['draft', 'active', 'done', 'cancelled'], 'closed', array['done', 'cancelled'],
      'levels', array['annual', 'quarterly', 'monthly', 'project'], 'parent', null, 'parent_required', false, 'project_required', false)
    when 'qa_audit' then jsonb_build_object('unit', 'quality_assurance',
      'statuses', array['planned', 'in_progress', 'done', 'cancelled'], 'closed', array['done', 'cancelled'],
      'levels', array['', 'satisfactory', 'needs_improvement', 'unsatisfactory'], 'parent', null, 'parent_required', false, 'project_required', false)
    when 'ncr' then jsonb_build_object('unit', 'quality_control',
      'statuses', array['open', 'in_progress', 'closed'], 'closed', array['closed'],
      'levels', array['minor', 'major', 'critical'], 'parent', 'qc_test', 'parent_required', false, 'project_required', false)
    when 'followup_task' then jsonb_build_object('unit', 'follow_up',
      'statuses', array['open', 'done', 'cancelled'], 'closed', array['done', 'cancelled'],
      'levels', array['normal', 'high', 'urgent'], 'parent', null, 'parent_required', false, 'project_required', false)
    when 'safety_inspection' then jsonb_build_object('unit', 'safety',
      'statuses', array['open', 'closed'], 'closed', array['closed'],
      'levels', array['excellent', 'good', 'acceptable', 'poor'], 'parent', null, 'parent_required', false, 'project_required', true)
    when 'safety_incident' then jsonb_build_object('unit', 'safety',
      'statuses', array['open', 'investigating', 'closed'], 'closed', array['closed'],
      'levels', array['near_miss', 'minor', 'major', 'critical'], 'parent', null, 'parent_required', false, 'project_required', false)
    when 'safety_violation' then jsonb_build_object('unit', 'safety',
      'statuses', array['open', 'closed'], 'closed', array['closed'],
      'levels', array['low', 'medium', 'high'], 'parent', 'safety_inspection', 'parent_required', false, 'project_required', true)
    when 'handover' then jsonb_build_object('unit', 'receiving',
      'statuses', array['scheduled', 'accepted', 'accepted_notes', 'rejected'], 'closed', array['accepted', 'accepted_notes', 'rejected'],
      'levels', array['initial', 'final', 'partial'], 'parent', null, 'parent_required', false, 'project_required', true)
    when 'punch_item' then jsonb_build_object('unit', 'receiving',
      'statuses', array['open', 'closed'], 'closed', array['closed'],
      'levels', array[''], 'parent', 'handover', 'parent_required', true, 'project_required', false)
    when 'qc_test' then jsonb_build_object('unit', 'quality_control',
      'statuses', array['pending', 'passed', 'failed'], 'closed', array['passed', 'failed'],
      'levels', array['concrete', 'soil', 'steel', 'asphalt', 'masonry', 'other'], 'parent', null, 'parent_required', false, 'project_required', true)
    when 'material_approval' then jsonb_build_object('unit', 'technical',
      'statuses', array['under_review', 'approved', 'approved_notes', 'rejected'], 'closed', array['approved', 'approved_notes', 'rejected'],
      'levels', array[''], 'parent', null, 'parent_required', false, 'project_required', true)
  end
$function$
;

CREATE OR REPLACE FUNCTION public.unit_app_section(p_unit text)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select case section when 'technical' then 'docs' else section end from public.org_units where key = p_unit
$function$
;

CREATE OR REPLACE FUNCTION public.has_grant(p_scope text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.profiles me
                  where me.id = auth.uid() and me.active and me.role is not null
                    and me.role::text not in ('security_auditor', 'employee', 'internal_audit')
                    and (me.locked_until is null or me.locked_until <= now())
                    and ((me.role::text = 'logistics_head' and public.logistics_scope(p_scope))
                         or exists (select 1 from public.user_grants g where g.user_id = me.id and g.scope = p_scope)))
$function$
;

CREATE OR REPLACE FUNCTION public.logistics_scope(p_scope text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select p_scope in ('stores:admin', 'stores:manager', 'stores:assets', 'procurement:admin', 'procurement:buyer',
                     'maintenance:admin', 'maintenance:manager')
$function$
;

CREATE OR REPLACE FUNCTION public.pr_sees_all()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.is_director() or public.has_grant('procurement:admin') or public.has_grant('procurement:buyer')
      or public.has_grant('procurement:audit') or public.has_grant('stores:manager') or public.is_dept_staff_of('logistics')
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
$function$
;

CREATE OR REPLACE FUNCTION public.unit_department(p_unit text)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select case u.section when 'heritage' then 'restoration' when 'acceptance' then 'acceptance'
                        when 'technical' then 'technical' end
    from public.org_units u where u.key = p_unit
$function$
;

update public.profiles set unit = null, unit_head = false
 where unit in ('antiquities', 'extracts', 'contracts_procurement') and coalesce(role::text, '') <> 'unit_head';
update public.profiles set active = false, role = null, unit = null, unit_head = false
 where unit in ('antiquities', 'extracts', 'contracts_procurement');
delete from public.unit_records where unit in ('antiquities', 'extracts', 'contracts_procurement');
delete from public.user_grants where scope in ('unit:antiquity_site', 'unit:antiquity_find');
delete from public.org_units where key in ('antiquities', 'extracts', 'contracts_procurement');
update public.org_units set name = 'الترميم والمباني التاريخية' where key = 'heritage';
alter table public.org_units drop constraint if exists org_units_section_check;
alter table public.org_units add constraint org_units_section_check
  check (section = any (array['heritage', 'planning_qa', 'safety', 'acceptance', 'technical']));
CREATE OR REPLACE FUNCTION public.set_user_access(p_user uuid, p_role app_role, p_department text, p_active boolean, p_full_name text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$
;
