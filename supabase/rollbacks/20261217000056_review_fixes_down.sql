-- التراجع عن الترحيل 56: يعيد current_date والمنح والسياسة كما كانت، ويحذف الدالتين الجديدتين.
do $m$
declare r record;
begin
  for r in
    select p.oid, pg_get_functiondef(p.oid) as def
      from pg_proc p join pg_namespace s on s.oid = p.pronamespace
     where s.nspname = 'public' and p.prokind in ('f', 'p') and p.proname not in ('ly_today', 'fin_disb_extracts')
       and p.prosrc like '%public.ly_today()%'
  loop
    execute replace(r.def, 'public.ly_today()', 'current_date');
  end loop;
  for r in
    select c.table_name, c.column_name from information_schema.columns c
     where c.table_schema = 'public' and c.column_default like '%ly_today()%'
  loop
    execute format('alter table public.%I alter column %I set default current_date', r.table_name, r.column_name);
  end loop;
end $m$;
grant execute on function public.chat_sys(uuid, text), public.sec_last_seen(uuid), public.chat_cfg(text, jsonb),
  public.chat_audience_ok(jsonb), public.chat_clean_audience(jsonb), public.audit_row_hash(public.audit_log, text),
  public.sec_rate_hit(text, integer, integer) to authenticated;
drop policy if exists fin_disbursements_read on public.fin_disbursements;
create policy fin_disbursements_read on public.fin_disbursements for select to authenticated using (public.finance_can_view());
drop function if exists public.fin_disb_extracts();
drop function if exists public.ly_today();
