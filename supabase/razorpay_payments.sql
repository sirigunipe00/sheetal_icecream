-- Razorpay online payment columns for Sheetal orders.
-- Run once in Supabase SQL editor. Safe to re-run.

begin;

alter table public.orders
  add column if not exists razorpay_order_id text;

alter table public.orders
  add column if not exists razorpay_payment_id text;

alter table public.orders
  add column if not exists razorpay_signature text;

-- payment_status values used by the app:
--   pending | paid | failed
-- (COD stays pending until settled elsewhere if needed.)

create index if not exists orders_razorpay_order_id_idx
  on public.orders (razorpay_order_id);

create index if not exists orders_payment_status_idx
  on public.orders (payment_status);

-- Allow awaiting_payment for prepaid (online) before Razorpay success.
do $$
declare
  r record;
begin
  for r in
    select c.conname
    from pg_constraint c
    join pg_class t on t.oid = c.conrelid
    join pg_namespace n on n.oid = t.relnamespace
    where n.nspname = 'public'
      and t.relname = 'orders'
      and c.contype = 'c'
      and pg_get_constraintdef(c.oid) ilike '%status%'
  loop
    execute format('alter table public.orders drop constraint %I', r.conname);
  end loop;

  begin
    alter table public.orders
      add constraint orders_status_check
      check (
        lower(status) in (
          'awaiting_payment',
          'placed',
          'preparing',
          'out_for_delivery',
          'delivered',
          'cancelled'
        )
      );
  exception
    when duplicate_object then null;
  end;
end $$;

-- Skip partner notify until online orders are paid.
create or replace function public.notify_online_drivers()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  radius_km constant double precision := 8;
  center_lat double precision;
  center_lng double precision;
  inserted int := 0;
begin
  if new.status is distinct from 'placed' then
    return new;
  end if;

  -- Prepaid: do not alert partners until payment_status = paid.
  if coalesce(new.payment_method, 'cod') = 'online'
     and coalesce(new.payment_status, '') is distinct from 'paid' then
    return new;
  end if;

  center_lat := new.delivery_lat;
  center_lng := new.delivery_lng;

  if center_lat is null or center_lng is null then
    begin
      select s.latitude, s.longitude
        into center_lat, center_lng
      from public.delivery_stores s
      where s.id = 1;
    exception when others then
      null;
    end;
  end if;

  if center_lat is not null and center_lng is not null
     and to_regclass('public.drivers') is not null
     and to_regclass('public.driver_order_alerts') is not null then
    insert into public.driver_order_alerts (driver_id, order_id, status, distance_km)
    select
      d.id,
      new.id,
      'pending',
      round(public.haversine_km(center_lat, center_lng, d.latitude, d.longitude)::numeric, 2)
    from public.drivers d
    where d.is_online = true
      and d.latitude is not null
      and d.longitude is not null
      and public.haversine_km(center_lat, center_lng, d.latitude, d.longitude) <= radius_km
    on conflict (driver_id, order_id) do nothing;
    get diagnostics inserted = row_count;
  end if;

  if inserted = 0
     and to_regclass('public.drivers') is not null
     and to_regclass('public.driver_order_alerts') is not null then
    insert into public.driver_order_alerts (driver_id, order_id, status, distance_km)
    select d.id, new.id, 'pending', null
    from public.drivers d
    where d.is_online = true
    on conflict (driver_id, order_id) do nothing;
  end if;

  begin
    perform public.request_nearby_driver_push(new.id);
  exception when others then
    null;
  end;

  return new;
end;
$$;

-- One-active-order also blocks while awaiting_payment.
create or replace function public.enforce_one_active_order()
returns trigger
language plpgsql
as $$
begin
  if lower(coalesce(new.status, 'placed')) in (
    'awaiting_payment', 'placed', 'preparing', 'out_for_delivery'
  ) then
    if exists (
      select 1
      from public.orders o
      where o.user_id = new.user_id
        and o.id is distinct from new.id
        and lower(o.status) in (
          'awaiting_payment', 'placed', 'preparing', 'out_for_delivery'
        )
    ) then
      raise exception 'Customer already has an active order'
        using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;

commit;
