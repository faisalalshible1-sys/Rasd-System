-- التراجع عن الترحيل 59: يحذف دالة الإسناد الموحدة وعمود الصفة، ويعيد شرط «موظف القسم» (قسم إلزامي).
-- موظف القسم المربوط بوحدة دون قسم يُوقف حسابه حتى يُسند إليه قسم.
set local app.trusted = 'on';
update public.profiles set active = false, role = null
 where role::text = 'dept_staff' and department is null;
drop function if exists public.set_user_placement(uuid, public.app_role, text, text, boolean, text, boolean, text);
alter table public.profiles drop constraint if exists profiles_title_check;
alter table public.profiles drop column if exists title;
alter table public.profiles drop constraint if exists dept_staff_needs_department;
alter table public.profiles add constraint dept_staff_needs_department
  check (role::text is distinct from 'dept_staff' or department is not null);
