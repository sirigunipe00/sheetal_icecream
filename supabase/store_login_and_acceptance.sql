-- ============================================================================
-- Sheetal store app
--   * One login per store staff member, linked to a warehouse
--   * 60-second accept / reject window (store_assigned_at)
--   * Optional auto-accept when that minute elapses
--   * Reject for missing stock marks those products unavailable and
--     reassigns the order to the next warehouse (existing failover)
--   * Drivers are alerted only after the store accepts
--
-- Safe to re-run. Apply on the Sheetal Supabase project.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- Store login accounts
-- ----------------------------------------------------------------------------
create table if not exists public.store_accounts (
  id uuid primary key references auth.users(id) on delete cascade,
  warehouse_id uuid not null references public.warehouses(id) on delete cascade,
  full_name text not null,
  phone text,
  email text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists store_accounts_warehouse_idx
  on public.store_accounts (warehouse_id)
  where is_active = true;

alter table public.warehouses
  add column if not exists auto_accept boolean not null default false;

alter table public.orders
  add column if not exists store_assigned_at timestamptz;

update public.orders
set store_assigned_at = coalesce(store_responded_at, now())
where store_assigned_at is null;

-- ----------------------------------------------------------------------------
-- Stamp the 60-second response window when an order is assigned
-- ----------------------------------------------------------------------------
create or replace function public.orders_stamp_store_assignment()
returns trigger
language plpgsql
as $$
begin
  if tg_op = 'INSERT' then
    if new.store_assigned_at is null then
      new.store_assigned_at := now();
    end if;
  elsif new.warehouse_id is distinct from old.warehouse_id then
    new.store_assigned_at := now();
  end if;
  return new;
end;
$$;

drop trigger if exists orders_stamp_store_assignment_trg on public.orders;
create trigger orders_stamp_store_assignment_trg
  before insert or update of warehouse_id on public.orders
  for each row
  execute function public.orders_stamp_store_assignment();

-- Realtime filters on warehouse_id need the full row.
alter table public.orders replica identity full;

-- ----------------------------------------------------------------------------
-- Helpers
-- ----------------------------------------------------------------------------
create or replace function public.is_store_for_warehouse(p_warehouse_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.store_accounts sa
    where sa.id = auth.uid()
      and sa.is_active = true
      and sa.warehouse_id = p_warehouse_id
  );
$$;

create or replace function public.register_store_account(
  p_store_code text,
  p_full_name text,
  p_phone text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_code text := upper(trim(coalesce(p_store_code, '')));
  v_name text := trim(coalesce(p_full_name, ''));
  v_wh public.warehouses%rowtype;
  v_row public.store_accounts%rowtype;
begin
  if v_uid is null then
    raise exception 'Please log in.' using errcode = '28000';
  end if;
  if v_code = '' then
    raise exception 'Enter the store code.' using errcode = '22023';
  end if;
  if length(v_name) < 2 then
    raise exception 'Enter the staff name.' using errcode = '22023';
  end if;

  select * into v_wh
  from public.warehouses w
  where w.is_active = true
    and upper(w.code) = v_code
  limit 1;

  if v_wh.id is null then
    raise exception 'No active store found for code %.', v_code
      using errcode = 'P0002';
  end if;

  insert into public.store_accounts (
    id, warehouse_id, full_name, phone, email, is_active
  )
  values (
    v_uid,
    v_wh.id,
    v_name,
    nullif(trim(coalesce(p_phone, '')), ''),
    (select email from auth.users where id = v_uid),
    true
  )
  on conflict (id) do update
    set full_name = excluded.full_name,
        phone = coalesce(excluded.phone, public.store_accounts.phone),
        email = excluded.email,
        warehouse_id = excluded.warehouse_id,
        is_active = true,
        updated_at = now()
  returning * into v_row;

  return jsonb_build_object(
    'ok', true,
    'account_id', v_row.id,
    'warehouse_id', v_wh.id,
    'warehouse_code', v_wh.code,
    'warehouse_name', v_wh.name,
    'auto_accept', v_wh.auto_accept
  );
end;
$$;

create or replace function public.set_store_auto_accept(p_enabled boolean)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_wh uuid;
begin
  if v_uid is null then
    raise exception 'Please log in.' using errcode = '28000';
  end if;

  select warehouse_id into v_wh
  from public.store_accounts
  where id = v_uid and is_active = true;

  if v_wh is null then
    raise exception 'This login is not linked to a store.' using errcode = '42501';
  end if;

  update public.warehouses
  set auto_accept = coalesce(p_enabled, false),
      updated_at = now()
  where id = v_wh;

  return jsonb_build_object('ok', true, 'auto_accept', coalesce(p_enabled, false));
end;
$$;

-- ----------------------------------------------------------------------------
-- Accept / reject (store staff of the assigned warehouse, or admin)
-- Accept keeps status = placed so a delivery partner can still claim it.
-- ----------------------------------------------------------------------------
create or replace function public.store_respond_order(
  p_order_id uuid,
  p_action text,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_action text := lower(trim(coalesce(p_action, '')));
  v_next_wh uuid;
  v_next_name text;
  v_reason text := nullif(trim(coalesce(p_reason, '')), '');
begin
  if v_uid is null then
    raise exception 'Please log in.' using errcode = '28000';
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'Order not found.' using errcode = 'P0002';
  end if;

  if not (
    public.is_sheetal_admin()
    or public.is_store_for_warehouse(v_order.warehouse_id)
  ) then
    raise exception 'Only this store or an admin can respond to the order.'
      using errcode = '42501';
  end if;

  if v_action not in ('accept', 'reject') then
    raise exception 'Action must be accept or reject.' using errcode = '22023';
  end if;

  if lower(coalesce(v_order.status, '')) in ('delivered', 'cancelled') then
    raise exception 'Order is already %.', v_order.status using errcode = 'P0001';
  end if;

  if lower(coalesce(v_order.store_status, '')) in ('accepted', 'rejected')
     and v_action = 'accept'
     and lower(v_order.store_status) = 'accepted' then
    return jsonb_build_object(
      'ok', true,
      'action', 'accepted',
      'order', to_jsonb(v_order)
    );
  end if;

  if v_action = 'accept' then
    update public.orders
    set store_status = 'accepted',
        store_responded_at = now(),
        store_reject_reason = null,
        updated_at = now()
    where id = v_order.id
    returning * into v_order;

    return jsonb_build_object(
      'ok', true,
      'action', 'accepted',
      'order', to_jsonb(v_order)
    );
  end if;

  -- Missing stock: stop offering those products from this store.
  if v_order.warehouse_id is not null
     and v_reason ilike '%stock%'
     and jsonb_typeof(coalesce(v_order.items, '[]'::jsonb)) = 'array' then
    update public.warehouse_inventory wi
    set is_available = false,
        stock_qty = 0,
        updated_at = now()
    from jsonb_array_elements(v_order.items) elem
    where wi.warehouse_id = v_order.warehouse_id
      and (elem->>'product_id') ~ '^[0-9]+$'
      and wi.product_id = (elem->>'product_id')::bigint;
  end if;

  if v_order.warehouse_id is not null then
    v_next_wh := public.find_nearest_warehouse(
      v_order.delivery_lat,
      v_order.delivery_lng,
      v_order.items,
      array[v_order.warehouse_id]
    );
  end if;

  if v_next_wh is not null then
    select name into v_next_name from public.warehouses where id = v_next_wh;

    update public.orders
    set warehouse_id = v_next_wh,
        warehouse_name = v_next_name,
        store_status = 'pending',
        store_reject_reason = v_reason,
        updated_at = now()
    where id = v_order.id
    returning * into v_order;

    insert into public.order_notifications (
      order_id, warehouse_id, recipient_role, event_type, title, body
    ) values
    (
      v_order.id, v_next_wh, 'store', 'order_reassigned',
      'Reassigned Order #' || v_order.order_number,
      'Previous store could not fulfill. Assigned to ' || v_next_name || '.'
    ),
    (
      v_order.id, v_next_wh, 'admin', 'order_reassigned',
      'Order #' || v_order.order_number || ' Reassigned',
      'Reassigned to ' || v_next_name || coalesce(' (' || v_reason || ')', '.')
    );

    return jsonb_build_object(
      'ok', true,
      'action', 'reassigned',
      'new_warehouse_id', v_next_wh,
      'new_warehouse_name', v_next_name,
      'order', to_jsonb(v_order)
    );
  end if;

  update public.orders
  set store_status = 'rejected',
      store_responded_at = now(),
      store_reject_reason = coalesce(v_reason, 'Rejected by store'),
      status = 'cancelled',
      cancel_reason = 'rejected_by_store',
      updated_at = now()
  where id = v_order.id
  returning * into v_order;

  if to_regclass('public.driver_order_alerts') is not null then
    update public.driver_order_alerts
    set status = 'expired', responded_at = now()
    where order_id = v_order.id and status = 'pending';
  end if;

  return jsonb_build_object(
    'ok', true,
    'action', 'rejected',
    'order', to_jsonb(v_order)
  );
end;
$$;

-- Auto-accept this store's pending orders once the 60-second window has elapsed.
create or replace function public.store_auto_accept_due()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_wh uuid;
  v_count int := 0;
begin
  if v_uid is null then
    raise exception 'Please log in.' using errcode = '28000';
  end if;

  select sa.warehouse_id into v_wh
  from public.store_accounts sa
  join public.warehouses w on w.id = sa.warehouse_id
  where sa.id = v_uid
    and sa.is_active = true
    and w.auto_accept = true;

  if v_wh is null then
    return jsonb_build_object('ok', true, 'accepted', 0);
  end if;

  update public.orders o
  set store_status = 'accepted',
      store_responded_at = now(),
      store_reject_reason = null,
      updated_at = now()
  where o.warehouse_id = v_wh
    and lower(coalesce(o.store_status, 'pending')) = 'pending'
    and lower(coalesce(o.status, '')) = 'placed'
    and o.store_assigned_at is not null
    and o.store_assigned_at <= now() - interval '60 seconds';

  get diagnostics v_count = row_count;

  return jsonb_build_object('ok', true, 'accepted', v_count);
end;
$$;

-- ----------------------------------------------------------------------------
-- Drivers hear about an order only after the store accepts it.
-- ----------------------------------------------------------------------------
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
  if new.driver_id is not null then
    return new;
  end if;
  if lower(coalesce(new.store_status, 'pending')) is distinct from 'accepted' then
    return new;
  end if;
  if tg_op = 'UPDATE'
     and lower(coalesce(old.store_status, '')) = 'accepted'
     and old.status is not distinct from 'placed'
     and old.driver_id is null then
    return new;
  end if;

  center_lat := new.delivery_lat;
  center_lng := new.delivery_lng;

  if center_lat is null or center_lng is null then
    select s.latitude, s.longitude
      into center_lat, center_lng
    from public.delivery_stores s
    where s.id = 1;
  end if;

  if center_lat is not null and center_lng is not null then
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
    on conflict (driver_id, order_id) do update
      set status = 'pending',
          responded_at = null,
          created_at = now(),
          distance_km = excluded.distance_km;
    get diagnostics inserted = row_count;
  end if;

  if inserted = 0 then
    insert into public.driver_order_alerts (driver_id, order_id, status, distance_km)
    select d.id, new.id, 'pending', null
    from public.drivers d
    where d.is_online = true
    on conflict (driver_id, order_id) do update
      set status = 'pending',
          responded_at = null,
          created_at = now(),
          distance_km = null;
  end if;

  perform public.request_nearby_driver_push(new.id);
  return new;
end;
$$;

drop trigger if exists orders_notify_drivers_on_store_accept on public.orders;
create trigger orders_notify_drivers_on_store_accept
  after update of store_status on public.orders
  for each row
  execute function public.notify_online_drivers();

-- Partners can claim an order only after the store has accepted it.
create or replace function public.accept_delivery_offer(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_driver uuid := auth.uid();
  v_order public.orders%rowtype;
  v_store public.delivery_stores%rowtype;
  v_items jsonb;
begin
  if v_driver is null then
    raise exception 'Not authenticated';
  end if;

  if not exists (select 1 from public.drivers d where d.id = v_driver) then
    raise exception 'Not a delivery partner';
  end if;

  update public.driver_order_alerts
  set status = 'accepted', responded_at = now()
  where order_id = p_order_id
    and driver_id = v_driver
    and status = 'pending';

  update public.orders
  set driver_id = v_driver,
      status = 'preparing',
      updated_at = now()
  where id = p_order_id
    and status = 'placed'
    and driver_id is null
    and lower(coalesce(store_status, 'pending')) = 'accepted'
  returning * into v_order;

  if v_order.id is null then
    return jsonb_build_object(
      'ok', false,
      'error', 'Order already taken, or the store has not accepted it yet'
    );
  end if;

  update public.driver_order_alerts
  set status = 'expired', responded_at = coalesce(responded_at, now())
  where order_id = p_order_id
    and driver_id <> v_driver
    and status = 'pending';

  select * into v_store from public.delivery_stores where id = 1;

  select coalesce(o.items, '[]'::jsonb) into v_items
  from public.orders o
  where o.id = p_order_id;

  if to_regclass('public.order_items') is not null then
    select coalesce(jsonb_agg(to_jsonb(oi) order by oi.id), v_items)
      into v_items
    from public.order_items oi
    where oi.order_id = p_order_id;
  end if;

  return jsonb_build_object(
    'ok', true,
    'order', to_jsonb(v_order) || jsonb_build_object('items', v_items),
    'store', to_jsonb(v_store)
  );
end;
$$;

-- ----------------------------------------------------------------------------
-- RLS
-- ----------------------------------------------------------------------------
alter table public.store_accounts enable row level security;

drop policy if exists "Staff read own store account" on public.store_accounts;
create policy "Staff read own store account"
  on public.store_accounts for select
  to authenticated
  using (id = auth.uid() or public.is_sheetal_admin());

drop policy if exists "Store staff read their order alerts" on public.order_notifications;
create policy "Store staff read their order alerts"
  on public.order_notifications for select
  to authenticated
  using (
    recipient_role = 'store'
    and public.is_store_for_warehouse(warehouse_id)
  );

grant select on public.store_accounts to authenticated;
grant execute on function public.register_store_account(text, text, text) to authenticated;
grant execute on function public.set_store_auto_accept(boolean) to authenticated;
grant execute on function public.store_auto_accept_due() to authenticated;
grant execute on function public.is_store_for_warehouse(uuid) to authenticated;

commit;

notify pgrst, 'reload schema';
