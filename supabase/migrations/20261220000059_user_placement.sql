-- الإصدار 3.9.0 — الترحيل 59: تفعيل الحساب بالجهة والصفة.
--
-- يختار المدير عند التفعيل «الجهة» من الهيكل كاملاً (الأقسام ووحداتها، والمكاتب ووحداتها) ثم «الصفة»
-- (رئيس قسم أو وحدة، مدير مكتب، موظف). يترجمها التطبيق إلى الدور والقسم والوحدة، وتحفظها دالة واحدة:
-- 1) profiles.title: الصفة للعرض (head رئيس، manager مدير مكتب، staff موظف). لا تغيّر صلاحية.
-- 2) «موظف قسم» يُربط بقسم أو بوحدة: موظف قسم التخطيط أو مكتب السلامة يُسند إلى وحدته دون قسم.
-- 3) set_user_placement: الدور والقسم والوحدة ورئاستها والصفة والتفعيل والاسم في عملية واحدة، فلا يتعثر
--    الانتقال بين دور يمنع الوحدة ودور يشترطها. وتبقى set_user_access وset_user_unit للنسخ السابقة.
-- لا تُمسّ بيانات. يعمل الملف مرتين دون ضرر.

alter table public.profiles add column if not exists title text;
alter table public.profiles drop constraint if exists profiles_title_check;
alter table public.profiles add constraint profiles_title_check check (title is null or title in ('head', 'manager', 'staff'));

alter table public.profiles drop constraint if exists dept_staff_needs_department;
alter table public.profiles add constraint dept_staff_needs_department
  check (role::text is distinct from 'dept_staff' or department is not null or unit is not null);

create or replace function public.set_user_placement(p_user uuid, p_role public.app_role, p_department text, p_unit text,
                                                     p_unit_head boolean, p_title text, p_active boolean,
                                                     p_full_name text default null)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  old_p  public.profiles;
  v_role text := p_role::text;
  v_unit text := nullif(btrim(coalesce(p_unit, '')), '');
  v_dept text := nullif(btrim(coalesce(p_department, '')), '');
  v_head boolean := false;
  v_title text := nullif(btrim(coalesce(p_title, '')), '');
  v_sec  text;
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
  if coalesce(p_active, false) and p_role is null then
    raise exception 'اختر الجهة والصفة قبل التفعيل' using errcode = '22023';
  end if;
  if v_title is not null and v_title not in ('head', 'manager', 'staff') then
    raise exception 'الصفة غير معروفة' using errcode = '22023';
  end if;

  -- الوحدة
  if v_role in ('security_auditor', 'employee', 'internal_audit', 'logistics_head') then
    v_unit := null;
  end if;
  if v_unit is not null then
    select section into v_sec from public.org_units where key = v_unit;
    if not found then
      raise exception 'الوحدة غير موجودة' using errcode = '22023';
    end if;
    v_head := coalesce(p_unit_head, false) or v_role = 'unit_head';
  end if;
  if v_role = 'unit_head' then
    if v_unit is null then
      raise exception 'اختر وحدة رئيس الوحدة' using errcode = '22023';
    end if;
    if v_sec in ('cycle', 'procurement') then
      raise exception 'وحدات مكتب العقود: اختر دور «مكتب العقود» مع الوحدة، وفعّل «رئيس الوحدة»' using errcode = '22023';
    end if;
  end if;

  -- القسم
  if v_role = 'dept_head' then
    if v_dept is null or not exists (select 1 from public.departments where key = v_dept) then
      raise exception 'اختر القسم' using errcode = '22023';
    end if;
    if v_dept = 'logistics' then
      raise exception 'لقسم الخدمات اللوجستية دوره الخاص: «رئيس قسم الخدمات اللوجستية»' using errcode = '22023';
    end if;
  elsif v_role = 'dept_staff' then
    if v_dept is null and v_unit is null then
      raise exception 'اختر القسم أو الوحدة' using errcode = '22023';
    end if;
    if v_dept is not null and not exists (select 1 from public.departments where key = v_dept) then
      raise exception 'القسم غير موجود' using errcode = '22023';
    end if;
    v_dept := coalesce(v_dept, public.unit_department(v_unit));
  elsif v_role = 'unit_head' then
    v_dept := public.unit_department(v_unit);
  elsif v_role = 'logistics_head' then
    v_dept := 'logistics';
  else
    v_dept := null;
  end if;

  perform set_config('app.trusted', 'on', true);
  update public.profiles
     set role = p_role,
         department = v_dept,
         unit = v_unit,
         unit_head = v_head,
         title = v_title,
         active = coalesce(p_active, false),
         full_name = coalesce(nullif(btrim(p_full_name), ''), full_name),
         activated_at = case when coalesce(p_active, false) and not old_p.active then now() else activated_at end,
         activated_by = case when coalesce(p_active, false) and not old_p.active then auth.uid() else activated_by end
   where id = p_user;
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
      'unit', jsonb_build_object('from', old_p.unit, 'to', v_unit),
      'unit_head', jsonb_build_object('from', old_p.unit_head, 'to', v_head),
      'title', jsonb_build_object('from', old_p.title, 'to', v_title),
      'active', jsonb_build_object('from', old_p.active, 'to', coalesce(p_active, false))),
    coalesce(nullif(old_p.full_name, ''), old_p.email));

  if coalesce(p_active, false) and not old_p.active then
    perform public.notify_user(p_user, 'activated', 'تم تفعيل حسابك', 'يمكنك الآن استخدام المنظومة');
  end if;
end;
$$;

revoke execute on function public.set_user_placement(uuid, public.app_role, text, text, boolean, text, boolean, text) from public, anon;
grant execute on function public.set_user_placement(uuid, public.app_role, text, text, boolean, text, boolean, text) to authenticated, service_role;
