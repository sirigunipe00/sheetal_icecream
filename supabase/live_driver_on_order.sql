-- =============================================================================
-- Live partner location for customer tracking (Blinkit-style)
-- Run once in Supabase SQL editor. Safe to re-run.
--
-- Why: customers often cannot SELECT public.drivers (RLS). We mirror the
-- partner GPS onto the customer's own order row + expose a secure RPC.
-- =============================================================================

begin;

alter table public.orders add column if not exists driver_lat double precision;
alter table public.orders add column if not exists driver_lng double precision;
alter table public.orders add column if not exists driver_heading double precision;
alter table public.orders add column if not exists driver_location_at timestamptz;

-- Customers may read the partner assigned to their active order.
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

-- Mirror partner GPS → active orders (customer already can SELECT own orders).
create or replace function public.sync_driver_location_to_orders()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.latitude is null or new.longitude is null then
    return new;
  end if;

  update public.orders
  set driver_lat = new.latitude,
      driver_lng = new.longitude,
      driver_location_at = now(),
      updated_at = now()
  where driver_id = new.id
    and lower(status) in ('placed', 'preparing', 'out_for_delivery');

  return new;
end;
$$;

drop trigger if exists drivers_sync_location_to_orders on public.drivers;
create trigger drivers_sync_location_to_orders
  after update of latitude, longitude on public.drivers
  for each row
  when (
    new.latitude is distinct from old.latitude
    or new.longitude is distinct from old.longitude
  )
  execute function public.sync_driver_location_to_orders();

-- Also sync once when a partner accepts / is assigned.
create or replace function public.copy_driver_location_on_assign()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_lat double precision;
  v_lng double precision;
begin
  if new.driver_id is null then
    return new;
  end if;
  if old.driver_id is not distinct from new.driver_id
     and old.status is not distinct from new.status then
    return new;
  end if;

  select d.latitude, d.longitude into v_lat, v_lng
  from public.drivers d
  where d.id = new.driver_id;

  if v_lat is not null and v_lng is not null then
    new.driver_lat := v_lat;
    new.driver_lng := v_lng;
    new.driver_location_at := now();
  end if;
  return new;
end;
$$;

drop trigger if exists orders_copy_driver_location_on_assign on public.orders;
create trigger orders_copy_driver_location_on_assign
  before update of driver_id, status on public.orders
  for each row
  execute function public.copy_driver_location_on_assign();

-- Secure RPC: customer reads live partner pin for their order.
create or replace function public.get_order_live_location(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.orders%rowtype;
  v_lat double precision;
  v_lng double precision;
  v_name text;
  v_phone text;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;

  select * into v_order from public.orders where id = p_order_id;
  if v_order.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  if v_order.user_id::text is distinct from auth.uid()::text then
    raise exception 'Not your order';
  end if;

  -- Start from mirrored columns on the order (always readable by owner).
  v_lat := v_order.driver_lat;
  v_lng := v_order.driver_lng;

  if v_order.driver_id is not null then
    select
      coalesce(d.latitude, v_order.driver_lat),
      coalesce(d.longitude, v_order.driver_lng),
      d.full_name,
      d.phone
      into v_lat, v_lng, v_name, v_phone
    from public.drivers d
    where d.id = v_order.driver_id;

    -- Keep order mirror fresh when RPC is used.
    if v_lat is not null and v_lng is not null then
      update public.orders
      set driver_lat = v_lat,
          driver_lng = v_lng,
          driver_location_at = now()
      where id = p_order_id
        and (
          driver_lat is distinct from v_lat
          or driver_lng is distinct from v_lng
        );
    end if;
  end if;

  if v_lat is null or v_lng is null then
    return jsonb_build_object(
      'ok', true,
      'has_location', false,
      'driver_id', v_order.driver_id,
      'status', v_order.status,
      'driver_name', v_name,
      'driver_phone', v_phone
    );
  end if;

  return jsonb_build_object(
    'ok', true,
    'has_location', true,
    'driver_id', v_order.driver_id,
    'status', v_order.status,
    'lat', v_lat,
    'lng', v_lng,
    'driver_name', v_name,
    'driver_phone', v_phone,
    'updated_at', v_order.driver_location_at
  );
end;
$$;

grant execute on function public.get_order_live_location(uuid) to authenticated;

commit;

do $$
begin
  begin
    alter publication supabase_realtime add table public.drivers;
  exception when others then null;
  end;
  begin
    alter publication supabase_realtime add table public.orders;
  exception when others then null;
  end;
end $$;

-- Backfill current active orders from drivers table.
update public.orders o
set driver_lat = d.latitude,
    driver_lng = d.longitude,
    driver_location_at = now()
from public.drivers d
where o.driver_id = d.id
  and lower(o.status) in ('placed', 'preparing', 'out_for_delivery')
  and d.latitude is not null
  and d.longitude is not null;
