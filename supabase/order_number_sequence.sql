-- Daily order numbers: ORD-YYYYMMDD-00001 (IST calendar day).
-- Safe to re-run.

begin;

create table if not exists public.order_daily_counters (
  day date primary key,
  last_seq integer not null default 0 check (last_seq >= 0)
);

alter table public.order_daily_counters enable row level security;

create or replace function public.next_order_number()
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_day date := (timezone('Asia/Kolkata', now()))::date;
  v_seq integer;
begin
  insert into public.order_daily_counters as c (day, last_seq)
  values (v_day, 1)
  on conflict (day) do update
    set last_seq = c.last_seq + 1
  returning c.last_seq into v_seq;

  return 'ORD-' || to_char(v_day, 'YYYYMMDD') || '-' || lpad(v_seq::text, 5, '0');
end;
$$;

revoke all on function public.next_order_number() from public;
grant execute on function public.next_order_number() to authenticated, service_role;

notify pgrst, 'reload schema';

commit;
