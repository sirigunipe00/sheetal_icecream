-- =============================================================================
-- No partner available: rebroadcast → then auto-cancel unassigned orders
-- Run once in Supabase SQL editor. Safe to re-run.
--
-- Timeline (from order created_at):
--   0–2 min  : searching nearby partners
--   2–5 min  : expand radius + rebroadcast to online free partners
--   ≥ 5 min  : auto-cancel (cancel_reason = no_driver_available)
-- =============================================================================

begin;

alter table public.orders
  add column if not exists cancel_reason text;

alter table public.orders
  add column if not exists partner_search_rounds integer not null default 0;

alter table public.orders
  add column if not exists partner_deadline_at timestamptz;

-- Stamp deadline with server now() (timestamptz) — avoids IST wall-clock skew.
create or replace function public.set_partner_deadline()
returns trigger
language plpgsql
as $$
begin
  if new.status = 'placed' and new.partner_deadline_at is null then
    new.partner_deadline_at := now() + interval '5 minutes';
  end if;
  return new;
end;
$$;

drop trigger if exists orders_set_partner_deadline on public.orders;
create trigger orders_set_partner_deadline
  before insert or update of status on public.orders
  for each row execute function public.set_partner_deadline();

-- Backfill open placed orders that never got a deadline.
update public.orders
set partner_deadline_at = now() + interval '5 minutes'
where status = 'placed'
  and driver_id is null
  and partner_deadline_at is null;

-- ---------------------------------------------------------------------------
-- Insert / refresh offers for online drivers within radius_km
-- Skips partners who already have an active delivery.
-- ---------------------------------------------------------------------------
create or replace function public.rebroadcast_order_offers(
  p_order_id uuid,
  p_radius_km double precision default 12
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.orders%rowtype;
  center_lat double precision;
  center_lng double precision;
  inserted int := 0;
begin
  select * into v_order from public.orders where id = p_order_id;
  if v_order.id is null then
    return 0;
  end if;
  if lower(v_order.status) is distinct from 'placed' or v_order.driver_id is not null then
    return 0;
  end if;

  center_lat := v_order.delivery_lat;
  center_lng := v_order.delivery_lng;
  if center_lat is null or center_lng is null then
    select s.latitude, s.longitude
      into center_lat, center_lng
    from public.delivery_stores s
    where s.id = 1;
  end if;

  -- Re-open previously rejected/expired alerts so partners can see it again.
  update public.driver_order_alerts
  set status = 'pending',
      responded_at = null,
      distance_km = case
        when center_lat is not null and center_lng is not null then (
          select round(
            public.haversine_km(center_lat, center_lng, d.latitude, d.longitude)::numeric,
            2
          )
          from public.drivers d
          where d.id = driver_order_alerts.driver_id
        )
        else distance_km
      end
  where order_id = p_order_id
    and status in ('rejected', 'expired')
    and exists (
      select 1 from public.drivers d
      where d.id = driver_order_alerts.driver_id
        and d.is_online = true
        and not exists (
          select 1 from public.orders o
          where o.driver_id = d.id
            and lower(o.status) in ('preparing', 'out_for_delivery')
        )
    );

  if center_lat is not null and center_lng is not null then
    insert into public.driver_order_alerts (driver_id, order_id, status, distance_km)
    select
      d.id,
      p_order_id,
      'pending',
      round(public.haversine_km(center_lat, center_lng, d.latitude, d.longitude)::numeric, 2)
    from public.drivers d
    where d.is_online = true
      and d.latitude is not null
      and d.longitude is not null
      and public.haversine_km(center_lat, center_lng, d.latitude, d.longitude) <= p_radius_km
      and not exists (
        select 1 from public.orders o
        where o.driver_id = d.id
          and lower(o.status) in ('preparing', 'out_for_delivery')
      )
    on conflict (driver_id, order_id) do update
      set status = 'pending',
          responded_at = null,
          distance_km = excluded.distance_km
      where public.driver_order_alerts.status in ('rejected', 'expired', 'pending');
    get diagnostics inserted = row_count;
  end if;

  if inserted = 0 then
    insert into public.driver_order_alerts (driver_id, order_id, status, distance_km)
    select d.id, p_order_id, 'pending', null
    from public.drivers d
    where d.is_online = true
      and not exists (
        select 1 from public.orders o
        where o.driver_id = d.id
          and lower(o.status) in ('preparing', 'out_for_delivery')
      )
    on conflict (driver_id, order_id) do update
      set status = 'pending',
          responded_at = null
      where public.driver_order_alerts.status in ('rejected', 'expired', 'pending');
    get diagnostics inserted = row_count;
  end if;

  begin
    perform public.request_nearby_driver_push(p_order_id);
  exception when others then
    null;
  end;

  return inserted;
end;
$$;

-- ---------------------------------------------------------------------------
-- Per-order processor (called from customer tracking poll + optional cron)
-- ---------------------------------------------------------------------------
create or replace function public.process_partner_search(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.orders%rowtype;
  v_age_sec double precision;
  v_deadline timestamptz;
  v_phase text;
  v_rebroadcasted int := 0;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;

  select * into v_order from public.orders where id = p_order_id;
  if v_order.id is null then
    return jsonb_build_object('ok', false, 'error', 'Order not found');
  end if;

  -- Owner-only (user_id may be text or uuid)
  if v_order.user_id::text is distinct from auth.uid()::text then
    -- Allow service role / drivers reading via other paths; customers only own orders.
    if not exists (select 1 from public.drivers d where d.id = auth.uid()) then
      raise exception 'Not your order';
    end if;
  end if;

  if v_order.driver_id is not null then
    return jsonb_build_object(
      'ok', true,
      'phase', 'assigned',
      'status', v_order.status,
      'driver_id', v_order.driver_id,
      'cancel_reason', v_order.cancel_reason
    );
  end if;

  if lower(v_order.status) = 'cancelled' then
    return jsonb_build_object(
      'ok', true,
      'phase', 'cancelled',
      'status', 'cancelled',
      'cancel_reason', coalesce(v_order.cancel_reason, 'cancelled')
    );
  end if;

  if lower(v_order.status) is distinct from 'placed' then
    return jsonb_build_object(
      'ok', true,
      'phase', 'assigned',
      'status', v_order.status
    );
  end if;

  v_deadline := coalesce(v_order.partner_deadline_at, now() + interval '5 minutes');
  -- Age from the 5-minute search window (timezone-safe).
  v_age_sec := 300 - extract(epoch from (v_deadline - now()));
  if v_age_sec < 0 then v_age_sec := 0; end if;

  -- Timeout: auto-cancel
  if now() >= v_deadline then
    update public.orders
    set status = 'cancelled',
        cancel_reason = 'no_driver_available',
        updated_at = now()
    where id = p_order_id
      and status = 'placed'
      and driver_id is null;

    update public.driver_order_alerts
    set status = 'expired',
        responded_at = coalesce(responded_at, now())
    where order_id = p_order_id
      and status = 'pending';

    return jsonb_build_object(
      'ok', true,
      'phase', 'cancelled',
      'status', 'cancelled',
      'cancel_reason', 'no_driver_available',
      'message', 'No delivery partner was available. Please try again.'
    );
  end if;

  -- Mid-window: expand + rebroadcast once (after ~2 minutes)
  if v_age_sec >= 120 and coalesce(v_order.partner_search_rounds, 0) < 1 then
    v_rebroadcasted := public.rebroadcast_order_offers(p_order_id, 15);
    update public.orders
    set partner_search_rounds = coalesce(partner_search_rounds, 0) + 1,
        updated_at = now()
    where id = p_order_id;
    v_phase := 'expanding';
  elsif v_age_sec >= 120 then
    v_phase := 'expanding';
  else
    v_phase := 'searching';
  end if;

  return jsonb_build_object(
    'ok', true,
    'phase', v_phase,
    'status', 'placed',
    'age_seconds', round(v_age_sec),
    'seconds_remaining', greatest(0, round(extract(epoch from (v_deadline - now())))),
    'rebroadcasted', v_rebroadcasted,
    'deadline_at', v_deadline
  );
end;
$$;

-- Batch sweeper for pg_cron / scheduled Edge Function (optional)
create or replace function public.process_all_unassigned_orders()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  r record;
  n_cancelled int := 0;
  n_rebroadcast int := 0;
  res jsonb;
begin
  for r in
    select id
    from public.orders
    where status = 'placed'
      and driver_id is null
      and created_at > now() - interval '2 hours'
  loop
    res := public.process_partner_search(r.id);
    if res->>'phase' = 'cancelled' then
      n_cancelled := n_cancelled + 1;
    elsif coalesce((res->>'rebroadcasted')::int, 0) > 0 then
      n_rebroadcast := n_rebroadcast + 1;
    end if;
  end loop;

  return jsonb_build_object(
    'ok', true,
    'cancelled', n_cancelled,
    'rebroadcast', n_rebroadcast
  );
end;
$$;

-- process_all uses security definer but process_partner_search checks auth.uid().
-- Provide an internal version for cron without user context:
create or replace function public.process_partner_search_internal(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.orders%rowtype;
  v_age_sec double precision;
  v_deadline timestamptz;
  v_phase text;
  v_rebroadcasted int := 0;
begin
  select * into v_order from public.orders where id = p_order_id;
  if v_order.id is null then
    return jsonb_build_object('ok', false);
  end if;

  if v_order.driver_id is not null or lower(v_order.status) is distinct from 'placed' then
    return jsonb_build_object(
      'ok', true,
      'phase', case when lower(v_order.status) = 'cancelled' then 'cancelled' else 'assigned' end,
      'status', v_order.status,
      'cancel_reason', v_order.cancel_reason
    );
  end if;

  v_deadline := coalesce(v_order.partner_deadline_at, now() + interval '5 minutes');
  v_age_sec := 300 - extract(epoch from (v_deadline - now()));
  if v_age_sec < 0 then v_age_sec := 0; end if;

  if now() >= v_deadline then
    update public.orders
    set status = 'cancelled',
        cancel_reason = 'no_driver_available',
        updated_at = now()
    where id = p_order_id
      and status = 'placed'
      and driver_id is null;

    update public.driver_order_alerts
    set status = 'expired',
        responded_at = coalesce(responded_at, now())
    where order_id = p_order_id
      and status = 'pending';

    return jsonb_build_object(
      'ok', true,
      'phase', 'cancelled',
      'status', 'cancelled',
      'cancel_reason', 'no_driver_available'
    );
  end if;

  if v_age_sec >= 120 and coalesce(v_order.partner_search_rounds, 0) < 1 then
    v_rebroadcasted := public.rebroadcast_order_offers(p_order_id, 15);
    update public.orders
    set partner_search_rounds = coalesce(partner_search_rounds, 0) + 1,
        updated_at = now()
    where id = p_order_id;
    v_phase := 'expanding';
  elsif v_age_sec >= 120 then
    v_phase := 'expanding';
  else
    v_phase := 'searching';
  end if;

  return jsonb_build_object(
    'ok', true,
    'phase', v_phase,
    'status', 'placed',
    'rebroadcasted', v_rebroadcasted,
    'seconds_remaining', greatest(0, round(extract(epoch from (v_deadline - now()))))
  );
end;
$$;

create or replace function public.process_all_unassigned_orders()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  r record;
  n_cancelled int := 0;
  n_rebroadcast int := 0;
  res jsonb;
begin
  for r in
    select id
    from public.orders
    where status = 'placed'
      and driver_id is null
      and created_at > now() - interval '2 hours'
  loop
    res := public.process_partner_search_internal(r.id);
    if res->>'phase' = 'cancelled' then
      n_cancelled := n_cancelled + 1;
    elsif coalesce((res->>'rebroadcasted')::int, 0) > 0 then
      n_rebroadcast := n_rebroadcast + 1;
    end if;
  end loop;

  return jsonb_build_object(
    'ok', true,
    'cancelled', n_cancelled,
    'rebroadcast', n_rebroadcast
  );
end;
$$;

grant execute on function public.rebroadcast_order_offers(uuid, double precision) to authenticated;
grant execute on function public.process_partner_search(uuid) to authenticated;
grant execute on function public.process_partner_search_internal(uuid) to authenticated;
grant execute on function public.process_all_unassigned_orders() to authenticated;

commit;

-- Optional: schedule every minute in Supabase (Dashboard → Database → Extensions → pg_cron)
-- select cron.schedule(
--   'sheetal-unassigned-orders',
--   '* * * * *',
--   $$select public.process_all_unassigned_orders();$$
-- );
