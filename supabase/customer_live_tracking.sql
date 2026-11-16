-- Customer live tracking: one active order + read assigned driver location
-- Run in Supabase SQL editor (project kmiuxdaaznmzdbhmrmmh). Safe to re-run.

begin;

-- Customers may SELECT the partner assigned to their in-progress order
-- (needed for Blinkit-style map movement on the customer app).
drop policy if exists "Customers read assigned driver location" on public.drivers;
create policy "Customers read assigned driver location"
  on public.drivers
  for select
  to authenticated
  using (
    exists (
      select 1
      from public.orders o
      where o.driver_id = drivers.id
        and o.user_id::text = auth.uid()::text
        and lower(o.status) in ('placed', 'preparing', 'out_for_delivery')
    )
  );

-- Optional DB guard: at most one active order per user
create or replace function public.enforce_one_active_order()
returns trigger
language plpgsql
as $$
begin
  if lower(coalesce(new.status, 'placed')) in ('placed', 'preparing', 'out_for_delivery') then
    if exists (
      select 1
      from public.orders o
      where o.user_id = new.user_id
        and o.id is distinct from new.id
        and lower(o.status) in ('placed', 'preparing', 'out_for_delivery')
    ) then
      raise exception 'Customer already has an active order'
        using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists orders_enforce_one_active on public.orders;
create trigger orders_enforce_one_active
  before insert or update of status, user_id
  on public.orders
  for each row
  execute function public.enforce_one_active_order();

commit;

-- Realtime: drivers + orders must be in the publication for live map updates.
do $$
begin
  begin
    alter publication supabase_realtime add table public.drivers;
  exception
    when duplicate_object then null;
  end;
  begin
    alter publication supabase_realtime add table public.orders;
  exception
    when duplicate_object then null;
  end;
end $$;
