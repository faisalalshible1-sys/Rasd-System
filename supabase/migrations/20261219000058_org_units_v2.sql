-- الإصدار 3.8.0 — الترحيل 58: إعادة تنظيم الوحدات.
--
-- 1) قسم الترميم: وحدتان — «وحدة المباني التاريخية» (الوحدة الحالية بسجلاتها وأعضائها، باسمها الجديد)
--    و«وحدة الآثار» الجديدة بسجلين: المواقع الأثرية، واللقى الأثرية التابعة لموقعها.
-- 2) مكتب العقود: «قسم المستخلصات» و«قسم المشتريات» وحدتان فيه.
-- 3) المشتريات انتقلت من الخدمات اللوجستية إلى مكتب العقود:
--    - مكتب العقود يطّلع على قسم المشتريات كاملاً.
--    - أعضاء «قسم المشتريات» لهم صلاحية «مسؤول المشتريات» ضمناً، ورئيسه معها «مدير النظام في المشتريات».
--    - رئيس الخدمات اللوجستية بقيت له المخازن والعهد والأصول والصيانة، وموظفو الخدمات اللوجستية لا يرون المشتريات كاملة.
-- مكتب التخطيط بقي بأقسامه الثلاثة: التخطيط، وضمان الجودة، والمتابعة. لا تُمسّ بيانات. يعمل الملف مرتين دون ضرر.

alter table public.org_units drop constraint if exists org_units_section_check;
alter table public.org_units add constraint org_units_section_check
  check (section = any (array['heritage', 'planning_qa', 'safety', 'acceptance', 'technical', 'cycle', 'procurement']));

update public.org_units set name = 'وحدة المباني التاريخية' where key = 'heritage';
insert into public.org_units (key, section, name, sort) values
  ('antiquities', 'heritage', 'وحدة الآثار', 1),
  ('extracts', 'cycle', 'قسم المستخلصات', 9),
  ('contracts_procurement', 'procurement', 'قسم المشتريات', 10)
on conflict (key) do update set section = excluded.section, name = excluded.name, sort = excluded.sort;

create or replace function public.unit_kind_spec(p_kind text)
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
    when 'antiquity_site' then jsonb_build_object('unit', 'antiquities',
      'statuses', array['registered', 'documenting', 'excavating', 'protected'], 'closed', array[]::text[],
      'levels', array['good', 'fair', 'poor', 'critical'], 'parent', null, 'parent_required', false, 'project_required', false)
    when 'antiquity_find' then jsonb_build_object('unit', 'antiquities',
      'statuses', array['registered', 'under_conservation', 'stored', 'delivered'], 'closed', array['delivered'],
      'levels', array['good', 'fair', 'poor', 'critical'], 'parent', 'antiquity_site', 'parent_required', true, 'project_required', false)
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
$function$;

-- قسم الوحدة في التطبيق: وحدة الشؤون الفنية في «docs»، وغيرها باسم قسمها
create or replace function public.unit_app_section(p_unit text)
returns text
language sql stable security definer set search_path = public
as $$
  select case section when 'technical' then 'docs' else section end from public.org_units where key = p_unit
$$;

-- رئيس الخدمات اللوجستية: المخازن والعهد والأصول والصيانة (المشتريات انتقلت إلى مكتب العقود)
create or replace function public.logistics_scope(p_scope text)
returns boolean
language sql immutable set search_path = public
as $$
  select p_scope in ('stores:admin', 'stores:manager', 'stores:assets', 'maintenance:admin', 'maintenance:manager')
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
                         or (me.unit = 'contracts_procurement' and p_scope = 'procurement:buyer')
                         or (me.unit = 'contracts_procurement' and me.unit_head and p_scope = 'procurement:admin')
                         or exists (select 1 from public.user_grants g where g.user_id = me.id and g.scope = p_scope)))
$$;

create or replace function public.pr_sees_all()
returns boolean
language sql stable security definer set search_path = public
as $$
  select public.is_director() or coalesce(public.my_role()::text = 'contracts', false)
      or public.has_grant('procurement:admin') or public.has_grant('procurement:buyer')
      or public.has_grant('procurement:audit') or public.has_grant('stores:manager')
$$;

-- قسم وحدة رئيس الوحدة: الترميم لوحدتيه، ومكتب العقود لوحدتيه (لا قسم من الأقسام الهندسية)
create or replace function public.unit_department(p_unit text)
returns text
language sql stable security definer set search_path = public
as $$
  select case u.section when 'heritage' then 'restoration' when 'acceptance' then 'acceptance'
                        when 'technical' then 'technical' end
    from public.org_units u where u.key = p_unit
$$;

-- رئيس الوحدة لا يُسند إلى وحدات مكتب العقود (له دور «مكتب العقود» مع رئاسة الوحدة)
create or replace function public.set_user_access(p_user uuid, p_role app_role, p_department text, p_active boolean, p_full_name text DEFAULT NULL::text)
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
  if v_role = 'unit_head' and exists (select 1 from public.org_units where key = old_p.unit and section in ('cycle', 'procurement')) then
    raise exception 'وحدات مكتب العقود: اختر دور «مكتب العقود» مع الوحدة، وفعّل «رئيس الوحدة»' using errcode = '22023';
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
$function$;

create or replace function public.set_user_unit(p_user uuid, p_unit text, p_head boolean DEFAULT false)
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
  if old_p.role::text = 'unit_head' and exists (select 1 from public.org_units where key = v_unit and section in ('cycle', 'procurement')) then
    raise exception 'وحدات مكتب العقود: اختر دور «مكتب العقود» مع الوحدة، وفعّل «رئيس الوحدة»' using errcode = '22023';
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
$function$;
