-- Stamp partner_deadline_at when an order becomes placed (insert OR status update).
-- Fixes countdown resetting to 5:00 on reopen when deadline was never persisted
-- for online prepaid orders that start as awaiting_payment.

create or replace function public.set_partner_deadline()
returns trigger
language plpgsql
as $$
begin
  if lower(coalesce(new.status, '')) = 'placed'
     and new.partner_deadline_at is null then
    new.partner_deadline_at := now() + interval '5 minutes';
  end if;
  return new;
end;
$$;

drop trigger if exists orders_set_partner_deadline on public.orders;
create trigger orders_set_partner_deadline
  before insert or update of status on public.orders
  for each row
  execute function public.set_partner_deadline();

-- Backfill open placed / awaiting store-accept orders that never got a deadline.
update public.orders
set partner_deadline_at = created_at + interval '5 minutes'
where lower(status) in ('placed', 'preparing')
  and driver_id is null
  and partner_deadline_at is null
  and created_at > now() - interval '1 day';
