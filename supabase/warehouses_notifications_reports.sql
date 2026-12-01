-- ============================================================================
-- Sheetal Ice Cream:
--   1. Warehouse Management (warehouses, warehouse_inventory,
--      nearest-store routing by location & product availability)
--   2. Automatic Order Notifications (store staff, admin, delivery agents,
--      customer) + Store Accept / Reject RPC with failover reassignment
--   3. Admin Sales & Financial Reports RPC + User/Admin Tax Invoice RPC
--
-- Safe to re-run (idempotent).
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- Helper: Haversine distance in km (create if missing)
-- ----------------------------------------------------------------------------
create or replace function public.haversine_km(
  lat1 double precision,
  lng1 double precision,
  lat2 double precision,
  lng2 double precision
)
returns double precision
language sql
immutable
as $$
  select 6371.0 * 2.0 * asin(
    sqrt(
      power(sin(radians((lat2 - lat1) / 2.0)), 2) +
      cos(radians(lat1)) * cos(radians(lat2)) *
      power(sin(radians((lng2 - lng1) / 2.0)), 2)
    )
  );
$$;

-- Helper: admin check (works with profiles.role = 'admin')
create or replace function public.is_sheetal_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.profiles p
    where p.id = auth.uid()
      and lower(p.role::text) = 'admin'
  );
$$;

-- ----------------------------------------------------------------------------
-- 1. WAREHOUSES TABLE
-- ----------------------------------------------------------------------------
create table if not exists public.warehouses (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null,
  phone text not null default '+91 73000 51000',
  email text,
  address text not null,
  city text not null default 'Hyderabad',
  pincode text,
  latitude double precision,
  longitude double precision,
  service_radius_km double precision not null default 12,
  gstin text default '36AABCS1429B1ZB',
  is_active boolean not null default true,
  is_central boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists warehouses_active_idx
  on public.warehouses (is_active, is_central);

-- Seed initial Central Store (from delivery_stores if present)
insert into public.warehouses (
  code, name, phone, address, city, latitude, longitude,
  service_radius_km, is_active, is_central
)
select
  'HYD-CENTRAL',
  coalesce(ds.name, 'Sheetal Central Store'),
  coalesce(ds.phone, '+91 73000 51000'),
  coalesce(ds.address, 'Sheetal Food World, Hyderabad'),
  'Hyderabad',
  coalesce(ds.latitude, 17.4239),
  coalesce(ds.longitude, 78.4583),
  15,
  true,
  true
from public.delivery_stores ds
where ds.id = 1
on conflict (code) do nothing;

-- Fallback seed if delivery_stores was empty
insert into public.warehouses (
  code, name, phone, address, city, latitude, longitude,
  service_radius_km, is_active, is_central
)
values (
  'HYD-CENTRAL',
  'Sheetal Central Store',
  '+91 73000 51000',
  'Sheetal Food World, Hyderabad',
  'Hyderabad',
  17.4239,
  78.4583,
  15,
  true,
  true
)
on conflict (code) do nothing;

-- ----------------------------------------------------------------------------
-- 1b. WAREHOUSE INVENTORY (per-store product availability)
-- ----------------------------------------------------------------------------
create table if not exists public.warehouse_inventory (
  id uuid primary key default gen_random_uuid(),
  warehouse_id uuid not null references public.warehouses(id) on delete cascade,
  product_id bigint not null references public.products(id) on delete cascade,
  stock_qty integer not null default 0,
  is_available boolean not null default true,
  updated_at timestamptz not null default now(),
  unique (warehouse_id, product_id)
);

create index if not exists warehouse_inventory_lookup_idx
  on public.warehouse_inventory (warehouse_id, product_id, is_available);

-- Backfill Central Store inventory from products table
insert into public.warehouse_inventory (warehouse_id, product_id, stock_qty, is_available)
select
  w.id,
  p.id,
  coalesce(p.stock_qty, 50),
  coalesce(p.is_active, true) and coalesce(p.stock_qty, 50) > 0
from public.warehouses w
cross join public.products p
where w.is_central = true
on conflict (warehouse_id, product_id) do nothing;

-- Drop unused warehouse_staff table if present
drop table if exists public.warehouse_staff cascade;

-- ----------------------------------------------------------------------------
-- 1d. ORDERS: warehouse, store accept/reject, and invoice columns
-- ----------------------------------------------------------------------------
alter table public.orders
  add column if not exists warehouse_id uuid references public.warehouses(id);

alter table public.orders
  add column if not exists warehouse_name text;

alter table public.orders
  add column if not exists store_status text not null default 'pending';

alter table public.orders
  add column if not exists store_responded_at timestamptz;

alter table public.orders
  add column if not exists store_reject_reason text;

alter table public.orders
  add column if not exists invoice_number text;

create index if not exists orders_warehouse_idx
  on public.orders (warehouse_id, created_at desc);

create index if not exists orders_store_status_idx
  on public.orders (store_status, created_at desc);

-- Sequence for human-friendly tax invoice numbers
create sequence if not exists public.invoice_number_seq start 1001;

-- Backfill existing orders with central warehouse & invoice numbers
update public.orders o
set
  warehouse_id = w.id,
  warehouse_name = w.name
from public.warehouses w
where w.is_central = true
  and o.warehouse_id is null;

update public.orders
set invoice_number = 'INV-' || to_char(coalesce(created_at, now()), 'YYYY') || '-' ||
                     lpad(nextval('public.invoice_number_seq')::text, 6, '0')
where invoice_number is null;

-- ----------------------------------------------------------------------------
-- 1e. NEAREST AVAILABLE WAREHOUSE ASSIGNMENT
-- ----------------------------------------------------------------------------
create or replace function public.find_nearest_warehouse(
  p_lat double precision,
  p_lng double precision,
  p_items jsonb default '[]'::jsonb,
  p_exclude_ids uuid[] default array[]::uuid[]
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_warehouse_id uuid;
  v_req_count int := 0;
begin
  if jsonb_typeof(coalesce(p_items, '[]'::jsonb)) = 'array' then
    select count(*)
    into v_req_count
    from jsonb_array_elements(p_items) elem
    where (elem->>'product_id') is not null
      and (elem->>'product_id') ~ '^[0-9]+$';
  end if;

  -- Pass 1: Active warehouse within radius that has all requested products in stock
  if p_lat is not null and p_lng is not null then
    select w.id into v_warehouse_id
    from public.warehouses w
    where w.is_active = true
      and not (w.id = any(coalesce(p_exclude_ids, array[]::uuid[])))
      and w.latitude is not null
      and w.longitude is not null
      and public.haversine_km(p_lat, p_lng, w.latitude, w.longitude) <= w.service_radius_km
      and (
        v_req_count = 0
        or not exists (
          select 1 from public.warehouse_inventory wi0
          where wi0.warehouse_id = w.id
        )
        or (
          select count(distinct wi.product_id)
          from public.warehouse_inventory wi
          join jsonb_array_elements(p_items) elem
            on wi.product_id = (elem->>'product_id')::bigint
          where wi.warehouse_id = w.id
            and wi.is_available = true
            and wi.stock_qty >= greatest(coalesce((elem->>'quantity')::int, 1), 1)
        ) >= v_req_count
      )
    order by public.haversine_km(p_lat, p_lng, w.latitude, w.longitude) asc,
             w.is_central desc
    limit 1;

    if v_warehouse_id is not null then
      return v_warehouse_id;
    end if;

    -- Pass 2: Nearest active warehouse regardless of radius/stock
    select w.id into v_warehouse_id
    from public.warehouses w
    where w.is_active = true
      and not (w.id = any(coalesce(p_exclude_ids, array[]::uuid[])))
      and w.latitude is not null
      and w.longitude is not null
    order by public.haversine_km(p_lat, p_lng, w.latitude, w.longitude) asc,
             w.is_central desc
    limit 1;

    if v_warehouse_id is not null then
      return v_warehouse_id;
    end if;
  end if;

  -- Pass 3: Central active warehouse fallback
  select w.id into v_warehouse_id
  from public.warehouses w
  where w.is_active = true
    and not (w.id = any(coalesce(p_exclude_ids, array[]::uuid[])))
  order by w.is_central desc, w.created_at asc
  limit 1;

  return v_warehouse_id;
end;
$$;

-- Trigger: auto-assign nearest warehouse + invoice_number on order insert
create or replace function public.orders_assign_warehouse_and_invoice()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_wh_id uuid;
  v_wh_name text;
begin
  if new.invoice_number is null or trim(new.invoice_number) = '' then
    new.invoice_number :=
      'INV-' || to_char(coalesce(new.created_at, now()), 'YYYY') || '-' ||
      lpad(nextval('public.invoice_number_seq')::text, 6, '0');
  end if;

  if new.warehouse_id is null then
    v_wh_id := public.find_nearest_warehouse(
      new.delivery_lat,
      new.delivery_lng,
      new.items
    );
    if v_wh_id is not null then
      select name into v_wh_name from public.warehouses where id = v_wh_id;
      new.warehouse_id := v_wh_id;
      new.warehouse_name := v_wh_name;
    end if;
  elsif new.warehouse_name is null then
    select name into v_wh_name from public.warehouses where id = new.warehouse_id;
    new.warehouse_name := v_wh_name;
  end if;

  if new.store_status is null or trim(new.store_status) = '' then
    new.store_status := 'pending';
  end if;

  return new;
end;
$$;

drop trigger if exists orders_assign_warehouse_and_invoice_trg on public.orders;
create trigger orders_assign_warehouse_and_invoice_trg
  before insert on public.orders
  for each row
  execute function public.orders_assign_warehouse_and_invoice();

-- ----------------------------------------------------------------------------
-- 2. AUTOMATIC ORDER NOTIFICATIONS TABLE & TRIGGERS
-- ----------------------------------------------------------------------------
create table if not exists public.order_notifications (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  warehouse_id uuid references public.warehouses(id) on delete set null,
  recipient_role text not null
    check (recipient_role in ('store', 'admin', 'driver', 'customer')),
  recipient_user_id text,
  event_type text not null,
  title text not null,
  body text not null,
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists order_notifications_role_idx
  on public.order_notifications (recipient_role, is_read, created_at desc);

create index if not exists order_notifications_warehouse_idx
  on public.order_notifications (warehouse_id, is_read, created_at desc);

-- Trigger function: emit notifications automatically on order lifecycle events
create or replace function public.emit_order_notifications()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order_num text := coalesce(new.order_number, left(new.id::text, 8));
  v_store text := coalesce(new.warehouse_name, 'Central Store');
  v_total text := coalesce(round(new.total)::text, '0');
begin
  -- A) New order placed (COD insert or Online payment confirmed -> placed)
  if (tg_op = 'INSERT' and lower(coalesce(new.status, '')) = 'placed')
     or (tg_op = 'UPDATE'
         and lower(coalesce(old.status, '')) = 'awaiting_payment'
         and lower(coalesce(new.status, '')) = 'placed') then
    -- Notify respective store staff
    insert into public.order_notifications (
      order_id, warehouse_id, recipient_role, event_type, title, body
    ) values (
      new.id,
      new.warehouse_id,
      'store',
      'order_placed',
      'New Order #' || v_order_num,
      coalesce(new.customer_name, 'Customer') || ' placed an order of ₹' || v_total ||
      ' for ' || v_store || '. Accept or reject now.'
    );

    -- Notify Admin
    insert into public.order_notifications (
      order_id, warehouse_id, recipient_role, event_type, title, body
    ) values (
      new.id,
      new.warehouse_id,
      'admin',
      'order_placed',
      'New Order #' || v_order_num || ' (' || v_store || ')',
      '₹' || v_total || ' · ' || upper(coalesce(new.payment_method, 'cod')) ||
      ' · Assigned to ' || v_store
    );
    return new;
  end if;

  if tg_op = 'UPDATE' then
    -- B) Store accepted / rejected
    if new.store_status is distinct from old.store_status then
      if lower(new.store_status) = 'accepted' then
        insert into public.order_notifications (
          order_id, warehouse_id, recipient_role, event_type, title, body
        ) values
        (
          new.id, new.warehouse_id, 'admin', 'store_accepted',
          'Store Accepted #' || v_order_num,
          v_store || ' accepted order #' || v_order_num || '.'
        ),
        (
          new.id, new.warehouse_id, 'driver', 'store_accepted',
          'Order Ready for Pickup #' || v_order_num,
          v_store || ' confirmed order #' || v_order_num || ' (₹' || v_total || ').'
        );
      elsif lower(new.store_status) = 'rejected' then
        insert into public.order_notifications (
          order_id, warehouse_id, recipient_role, event_type, title, body
        ) values
        (
          new.id, new.warehouse_id, 'admin', 'store_rejected',
          'Store Rejected #' || v_order_num,
          v_store || ' rejected order #' || v_order_num ||
          coalesce(': ' || nullif(new.store_reject_reason, ''), '.')
        ),
        (
          new.id, new.warehouse_id, 'customer', 'store_rejected',
          'Order #' || v_order_num || ' Update',
          'The assigned store could not fulfill your order.'
        );
      end if;
    end if;

    -- C) Status transitions (driver picked / delivered / cancelled)
    if lower(coalesce(new.status, '')) is distinct from lower(coalesce(old.status, '')) then
      if lower(new.status) = 'out_for_delivery' then
        insert into public.order_notifications (
          order_id, warehouse_id, recipient_role, recipient_user_id, event_type, title, body
        ) values
        (
          new.id, new.warehouse_id, 'admin', null, 'out_for_delivery',
          'Picked Up #' || v_order_num,
          'Delivery partner picked up order #' || v_order_num || ' from ' || v_store || '.'
        ),
        (
          new.id, new.warehouse_id, 'store', null, 'out_for_delivery',
          'Order #' || v_order_num || ' Picked Up',
          'Delivery partner is on the way to the customer.'
        ),
        (
          new.id, new.warehouse_id, 'customer', new.user_id::text, 'out_for_delivery',
          'Order #' || v_order_num || ' Out for Delivery',
          'Your order has been picked up and is on the way!'
        );
      elsif lower(new.status) = 'delivered' then
        insert into public.order_notifications (
          order_id, warehouse_id, recipient_role, recipient_user_id, event_type, title, body
        ) values
        (
          new.id, new.warehouse_id, 'admin', null, 'delivered',
          'Delivered #' || v_order_num,
          'Order #' || v_order_num || ' (₹' || v_total || ') delivered successfully.'
        ),
        (
          new.id, new.warehouse_id, 'store', null, 'delivered',
          'Delivered #' || v_order_num,
          'Order #' || v_order_num || ' was delivered to the customer.'
        ),
        (
          new.id, new.warehouse_id, 'customer', new.user_id::text, 'delivered',
          'Order #' || v_order_num || ' Delivered',
          'Enjoy your Sheetal treats! Your invoice is ready.'
        );
      elsif lower(new.status) = 'cancelled' then
        insert into public.order_notifications (
          order_id, warehouse_id, recipient_role, recipient_user_id, event_type, title, body
        ) values
        (
          new.id, new.warehouse_id, 'admin', null, 'cancelled',
          'Cancelled #' || v_order_num,
          'Order #' || v_order_num || ' was cancelled' ||
          coalesce(' (' || nullif(new.cancel_reason, '') || ')', '') || '.'
        ),
        (
          new.id, new.warehouse_id, 'store', null, 'cancelled',
          'Cancelled #' || v_order_num,
          'Order #' || v_order_num || ' was cancelled.'
        );
      end if;
    end if;

    -- D) Driver assigned
    if new.driver_id is not null and old.driver_id is distinct from new.driver_id then
      insert into public.order_notifications (
        order_id, warehouse_id, recipient_role, recipient_user_id, event_type, title, body
      ) values
      (
        new.id, new.warehouse_id, 'store', null, 'driver_assigned',
        'Partner Assigned #' || v_order_num,
        'A delivery partner accepted order #' || v_order_num || ' and is heading to store.'
      ),
      (
        new.id, new.warehouse_id, 'driver', new.driver_id::text, 'driver_assigned',
        'Pickup Assigned #' || v_order_num,
        'Head to ' || v_store || ' to pick up order #' || v_order_num || '.'
      );
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists orders_emit_notifications_trg on public.orders;
create trigger orders_emit_notifications_trg
  after insert or update of status, store_status, driver_id on public.orders
  for each row
  execute function public.emit_order_notifications();

-- ----------------------------------------------------------------------------
-- 2b. STORE STAFF ACCEPT / REJECT ORDER RPC (with nearest-store failover)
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
  v_is_allowed boolean := false;
  v_action text := lower(trim(coalesce(p_action, '')));
  v_next_wh uuid;
  v_next_name text;
begin
  if v_uid is null then
    raise exception 'Please log in.' using errcode = '28000';
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'Order not found.' using errcode = 'P0002';
  end if;

  v_is_allowed := public.is_sheetal_admin();

  if not v_is_allowed then
    raise exception 'Only store staff or admin can respond to orders.'
      using errcode = '42501';
  end if;

  if v_action not in ('accept', 'reject') then
    raise exception 'Action must be accept or reject.' using errcode = '22023';
  end if;

  if lower(coalesce(v_order.status, '')) in ('delivered', 'cancelled') then
    raise exception 'Order is already %.', v_order.status using errcode = 'P0001';
  end if;

  if v_action = 'accept' then
    update public.orders
    set store_status = 'accepted',
        store_responded_at = now(),
        store_reject_reason = null,
        status = case
          when lower(status) = 'placed' then 'preparing'
          else status
        end,
        updated_at = now()
    where id = v_order.id
    returning * into v_order;

    return jsonb_build_object(
      'ok', true,
      'action', 'accepted',
      'order', to_jsonb(v_order)
    );
  end if;

  -- Action = reject: try reassigning to next nearest available warehouse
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
        store_reject_reason = nullif(trim(coalesce(p_reason, '')), ''),
        updated_at = now()
    where id = v_order.id
    returning * into v_order;

    -- Notify the new store + admin about reassignment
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
      'Reassigned to ' || v_next_name || ' after store rejection.'
    );

    return jsonb_build_object(
      'ok', true,
      'action', 'reassigned',
      'new_warehouse_id', v_next_wh,
      'new_warehouse_name', v_next_name,
      'order', to_jsonb(v_order)
    );
  end if;

  -- No fallback warehouse -> reject & cancel order
  update public.orders
  set store_status = 'rejected',
      store_responded_at = now(),
      store_reject_reason = coalesce(nullif(trim(p_reason), ''), 'Rejected by store'),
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

-- ----------------------------------------------------------------------------
-- 3a. ADMIN SALES & FINANCIAL REPORTS RPC
-- ----------------------------------------------------------------------------
create or replace function public.get_admin_sales_report(
  p_from timestamptz default null,
  p_to timestamptz default null,
  p_warehouse_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_summary jsonb;
  v_by_warehouse jsonb;
  v_by_payment jsonb;
  v_daily jsonb;
  v_top_products jsonb;
begin
  if not public.is_sheetal_admin() then
    raise exception 'Only admins can view sales reports.' using errcode = '42501';
  end if;

  with filtered as (
    select *
    from public.orders o
    where (p_from is null or o.created_at >= p_from)
      and (p_to is null or o.created_at <= p_to)
      and (p_warehouse_id is null or o.warehouse_id = p_warehouse_id)
  )
  select jsonb_build_object(
    'total_orders', count(*),
    'delivered_orders', count(*) filter (where lower(status) = 'delivered'),
    'cancelled_orders', count(*) filter (where lower(status) = 'cancelled'),
    'active_orders', count(*) filter (where lower(status) in ('placed', 'preparing', 'out_for_delivery')),
    'gross_revenue', coalesce(sum(total) filter (where lower(status) <> 'cancelled'), 0),
    'delivered_revenue', coalesce(sum(total) filter (where lower(status) = 'delivered'), 0),
    'cancelled_value', coalesce(sum(total) filter (where lower(status) = 'cancelled'), 0),
    'subtotal_sum', coalesce(sum(subtotal) filter (where lower(status) <> 'cancelled'), 0),
    'delivery_fee_sum', coalesce(sum(delivery_fee) filter (where lower(status) <> 'cancelled'), 0),
    'handling_fee_sum', coalesce(sum(handling_fee) filter (where lower(status) <> 'cancelled'), 0),
    -- 5% GST inclusive estimate on non-cancelled orders
    'tax_estimate', round(coalesce(sum(total) filter (where lower(status) <> 'cancelled'), 0) * 5.0 / 105.0, 2),
    'avg_order_value', round(coalesce(avg(total) filter (where lower(status) <> 'cancelled'), 0), 2),
    'cod_revenue', coalesce(sum(total) filter (where lower(status) <> 'cancelled' and lower(coalesce(payment_method, 'cod')) = 'cod'), 0),
    'online_revenue', coalesce(sum(total) filter (where lower(status) <> 'cancelled' and lower(coalesce(payment_method, 'cod')) <> 'cod'), 0),
    'paid_revenue', coalesce(sum(total) filter (where lower(coalesce(payment_status, '')) = 'paid'), 0),
    'cod_orders', count(*) filter (where lower(status) <> 'cancelled' and lower(coalesce(payment_method, 'cod')) = 'cod'),
    'online_orders', count(*) filter (where lower(status) <> 'cancelled' and lower(coalesce(payment_method, 'cod')) <> 'cod')
  )
  into v_summary
  from filtered;

  with filtered as (
    select *
    from public.orders o
    where (p_from is null or o.created_at >= p_from)
      and (p_to is null or o.created_at <= p_to)
      and (p_warehouse_id is null or o.warehouse_id = p_warehouse_id)
  )
  select coalesce(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  into v_by_warehouse
  from (
    select
      f.warehouse_id,
      coalesce(f.warehouse_name, w.name, 'Unassigned') as warehouse_name,
      count(*) as total_orders,
      count(*) filter (where lower(f.status) = 'delivered') as delivered_orders,
      coalesce(sum(f.total) filter (where lower(f.status) <> 'cancelled'), 0) as revenue
    from filtered f
    left join public.warehouses w on w.id = f.warehouse_id
    group by f.warehouse_id, coalesce(f.warehouse_name, w.name, 'Unassigned')
    order by revenue desc
  ) t;

  with filtered as (
    select *
    from public.orders o
    where (p_from is null or o.created_at >= p_from)
      and (p_to is null or o.created_at <= p_to)
      and (p_warehouse_id is null or o.warehouse_id = p_warehouse_id)
      and lower(o.status) <> 'cancelled'
  )
  select coalesce(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  into v_daily
  from (
    select
      to_char(date_trunc('day', created_at), 'YYYY-MM-DD') as day,
      count(*) as orders,
      coalesce(sum(total), 0) as revenue
    from filtered
    group by date_trunc('day', created_at)
    order by date_trunc('day', created_at) desc
    limit 30
  ) t;

  with filtered as (
    select items
    from public.orders o
    where (p_from is null or o.created_at >= p_from)
      and (p_to is null or o.created_at <= p_to)
      and (p_warehouse_id is null or o.warehouse_id = p_warehouse_id)
      and lower(o.status) <> 'cancelled'
      and jsonb_typeof(coalesce(o.items, '[]'::jsonb)) = 'array'
  )
  select coalesce(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  into v_top_products
  from (
    select
      coalesce(elem->>'product_name', 'Ice Cream') as product_name,
      sum(greatest(coalesce((elem->>'quantity')::int, 1), 1)) as qty_sold,
      sum(coalesce((elem->>'line_total')::numeric, 0)) as revenue
    from filtered,
         jsonb_array_elements(filtered.items) as elem
    group by coalesce(elem->>'product_name', 'Ice Cream')
    order by revenue desc
    limit 10
  ) t;

  return jsonb_build_object(
    'summary', v_summary,
    'by_warehouse', v_by_warehouse,
    'daily_trend', v_daily,
    'top_products', v_top_products
  );
end;
$$;

-- ----------------------------------------------------------------------------
-- 3b. ORDER INVOICE RPC (for both Customer owner and Admin)
-- ----------------------------------------------------------------------------
create or replace function public.get_order_invoice(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_wh public.warehouses%rowtype;
  v_taxable numeric;
  v_gst numeric;
begin
  if v_uid is null then
    raise exception 'Please log in.' using errcode = '28000';
  end if;

  select * into v_order from public.orders where id = p_order_id;
  if not found then
    raise exception 'Order not found.' using errcode = 'P0002';
  end if;

  if coalesce(v_order.user_id::text, '') is distinct from v_uid::text
     and not public.is_sheetal_admin() then
    raise exception 'Not authorized to view this invoice.' using errcode = '42501';
  end if;

  if v_order.warehouse_id is not null then
    select * into v_wh from public.warehouses where id = v_order.warehouse_id;
  end if;

  -- GST 5% inclusive breakdown (CGST 2.5% + SGST 2.5%)
  v_gst := round(coalesce(v_order.total, 0) * 5.0 / 105.0, 2);
  v_taxable := round(coalesce(v_order.total, 0) - v_gst, 2);

  return jsonb_build_object(
    'invoice_number', coalesce(v_order.invoice_number, 'INV-' || v_order.order_number),
    'order_id', v_order.id,
    'order_number', v_order.order_number,
    'created_at', v_order.created_at,
    'status', v_order.status,
    'payment_method', v_order.payment_method,
    'payment_status', v_order.payment_status,
    'seller', jsonb_build_object(
      'name', coalesce(v_wh.name, v_order.warehouse_name, 'Sheetal Ice Cream'),
      'code', coalesce(v_wh.code, 'HYD-CENTRAL'),
      'address', coalesce(v_wh.address, 'Sheetal Food World, Hyderabad'),
      'city', coalesce(v_wh.city, 'Hyderabad'),
      'phone', coalesce(v_wh.phone, '+91 73000 51000'),
      'gstin', coalesce(v_wh.gstin, '36AABCS1429B1ZB')
    ),
    'customer', jsonb_build_object(
      'name', coalesce(v_order.customer_name, 'Customer'),
      'phone', coalesce(v_order.customer_phone, ''),
      'address', coalesce(v_order.address_text, '')
    ),
    'items', coalesce(v_order.items, '[]'::jsonb),
    'subtotal', coalesce(v_order.subtotal, 0),
    'delivery_fee', coalesce(v_order.delivery_fee, 0),
    'handling_fee', coalesce(v_order.handling_fee, 0),
    'taxable_value', v_taxable,
    'cgst', round(v_gst / 2.0, 2),
    'sgst', round(v_gst / 2.0, 2),
    'total_tax', v_gst,
    'total', coalesce(v_order.total, 0)
  );
end;
$$;

-- ----------------------------------------------------------------------------
-- RLS POLICIES & GRANTS
-- ----------------------------------------------------------------------------
alter table public.warehouses enable row level security;
alter table public.warehouse_inventory enable row level security;
alter table public.order_notifications enable row level security;

drop policy if exists "Everyone reads active warehouses" on public.warehouses;
create policy "Everyone reads active warehouses"
  on public.warehouses for select
  to authenticated, anon
  using (is_active = true or public.is_sheetal_admin());

drop policy if exists "Admins manage warehouses" on public.warehouses;
create policy "Admins manage warehouses"
  on public.warehouses for all
  to authenticated
  using (public.is_sheetal_admin())
  with check (public.is_sheetal_admin());

drop policy if exists "Everyone reads warehouse inventory" on public.warehouse_inventory;
create policy "Everyone reads warehouse inventory"
  on public.warehouse_inventory for select
  to authenticated, anon
  using (true);

drop policy if exists "Admins manage warehouse inventory" on public.warehouse_inventory;
create policy "Admins manage warehouse inventory"
  on public.warehouse_inventory for all
  to authenticated
  using (public.is_sheetal_admin())
  with check (public.is_sheetal_admin());

drop policy if exists "Users read relevant order notifications" on public.order_notifications;
create policy "Users read relevant order notifications"
  on public.order_notifications for select
  to authenticated
  using (
    public.is_sheetal_admin()
    or (recipient_role = 'customer' and recipient_user_id = auth.uid()::text)
    or (recipient_role = 'driver' and (recipient_user_id is null or recipient_user_id = auth.uid()::text))
  );

drop policy if exists "Users mark own notifications read" on public.order_notifications;
create policy "Users mark own notifications read"
  on public.order_notifications for update
  to authenticated
  using (
    public.is_sheetal_admin()
    or (recipient_role = 'customer' and recipient_user_id = auth.uid()::text)
    or (recipient_role = 'driver' and (recipient_user_id is null or recipient_user_id = auth.uid()::text))
  )
  with check (true);

grant select, insert, update, delete on public.warehouses to authenticated;
grant select on public.warehouses to anon;
grant select, insert, update, delete on public.warehouse_inventory to authenticated;
grant select on public.warehouse_inventory to anon;
grant select, update on public.order_notifications to authenticated;

grant execute on function public.find_nearest_warehouse(double precision, double precision, jsonb, uuid[]) to authenticated;
grant execute on function public.store_respond_order(uuid, text, text) to authenticated;
grant execute on function public.get_admin_sales_report(timestamptz, timestamptz, uuid) to authenticated;
grant execute on function public.get_order_invoice(uuid) to authenticated;

commit;

-- Enable realtime for order_notifications and warehouses
do $$
begin
  begin
    alter publication supabase_realtime add table public.order_notifications;
  exception when others then null;
  end;
  begin
    alter publication supabase_realtime add table public.warehouses;
  exception when others then null;
  end;
end $$;

notify pgrst, 'reload schema';
