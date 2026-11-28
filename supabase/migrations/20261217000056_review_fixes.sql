-- الإصدار 3.6.1 — الترحيل 56: إصلاحات المراجعة الشاملة.
--
-- 1) «اليوم» بتوقيت طرابلس في كل الدوال والقيم الافتراضية: كانت current_date (توقيت الخادم UTC) ترفض تاريخ اليوم
--    بين 00:00 و02:00 بتوقيت طرابلس في حالة المعالم والتخلص من الأصل والعهدة، وتسجّل تاريخ الأمس في الباقي.
-- 2) دوال داخلية كانت تنفّذها الواجهة بالمنح الافتراضي للمسجَّلين: رسائل النظام في المحادثات وآخر ظهور مستخدم وغيرها.
-- 3) قائمة المستخلصات القابلة للصرف لأصحاب الصلاحية المالية وإن لم يروا العقود (fin_disb_extracts).
-- 4) سياسة قراءة طلبات الصرف بصيغة التقييم مرة واحدة.
-- لا تُمسّ بيانات. يعمل الملف مرتين دون ضرر.

create or replace function public.ly_today()
returns date language sql stable set search_path = public
as $$ select (now() at time zone 'Africa/Tripoli')::date $$;
grant execute on function public.ly_today() to authenticated, service_role;

do $m$
declare r record;
begin
  for r in
    select p.oid, pg_get_functiondef(p.oid) as def
      from pg_proc p join pg_namespace s on s.oid = p.pronamespace
     where s.nspname = 'public' and p.prokind in ('f', 'p') and p.proname <> 'ly_today'
       and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
       and p.prosrc ~* '\mcurrent_date\M'
  loop
    execute regexp_replace(r.def, '\mcurrent_date\M', 'public.ly_today()', 'gi');
  end loop;
  for r in
    select c.table_name, c.column_name from information_schema.columns c
     where c.table_schema = 'public' and c.column_default ~* '^current_date$'
  loop
    execute format('alter table public.%I alter column %I set default public.ly_today()', r.table_name, r.column_name);
  end loop;
end $m$;

-- الدوال الداخلية: لا تُنفَّذ من الواجهة (تستدعيها دوال المنظومة بصلاحية مالكها)
revoke execute on function public.chat_sys(uuid, text) from public, anon, authenticated;
revoke execute on function public.sec_last_seen(uuid) from public, anon, authenticated;
revoke execute on function public.chat_cfg(text, jsonb) from public, anon, authenticated;
revoke execute on function public.chat_audience_ok(jsonb) from public, anon, authenticated;
revoke execute on function public.chat_clean_audience(jsonb) from public, anon, authenticated;
revoke execute on function public.audit_row_hash(public.audit_log, text) from public, anon, authenticated;
revoke execute on function public.sec_rate_hit(text, integer, integer) from public, anon, authenticated;

-- قراءة طلبات الصرف: تُقيَّم الصلاحية مرة واحدة لكل استعلام
drop policy if exists fin_disbursements_read on public.fin_disbursements;
create policy fin_disbursements_read on public.fin_disbursements for select to authenticated
  using ((select public.finance_can_view()));

-- المستخلصات القابلة للصرف وما سبق طلب صرفه، لأصحاب الصلاحية المالية وحدهم
create or replace function public.fin_disb_extracts()
returns table (id uuid, project_id uuid, project_label text, seq integer, kind text, ref_no text, status text,
               net numeric, paid numeric, retention numeric, remaining numeric, retention_registered boolean, company text)
language sql stable security definer set search_path = public
as $$
  select e.id, e.project_id,
         coalesce(nullif(btrim(p.name), ''), case when coalesce(p.contract_no, '') <> '' then 'عقد ' || p.contract_no end, p.assign_no, 'عقد'),
         e.seq, e.kind, e.ref_no, e.status, e.net_amount, e.paid_amount, e.retention,
         public.fin_extract_remaining(e.id, null),
         exists (select 1 from public.fin_guarantees g where g.extract_id = e.id),
         coalesce(p.company, '')
    from public.contract_extracts e
    join public.projects p on p.id = e.project_id
   where public.finance_can_view()
     and (e.status in ('approved', 'referred', 'paid')
          or exists (select 1 from public.fin_disbursements d where d.extract_id = e.id))
$$;
revoke all on function public.fin_disb_extracts() from public, anon;
grant execute on function public.fin_disb_extracts() to authenticated, service_role;
