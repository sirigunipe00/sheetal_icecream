-- Order cancellation + Razorpay refund plumbing.
-- Safe to re-run.
--
-- Rules:
--   1) Once status = cancelled, cancel is a no-op (never cancel twice).
--   2) If payment was captured (paid), set payment_status = refund_pending.
--   3) Edge Function `refund-razorpay-payment` completes the Razorpay refund.

begin;

alter table public.orders
  add column if not exists razorpay_refund_id text;

alter table public.orders
  add column if not exists refunded_at timestamptz;

alter table public.orders
  add column if not exists refund_error text;

create index if not exists orders_refund_pending_idx
  on public.orders (payment_status)
  where lower(coalesce(payment_status, '')) = 'refund_pending';

-- ----------------------------------------------------------------------------
-- Core: mark cancelled exactly once + queue refund when paid
-- ----------------------------------------------------------------------------
create or replace function public.finalize_order_cancellation(
  p_order_id uuid,
  p_reason text default 'cancelled'
)
returns public.orders
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.orders%rowtype;
  v_reason text := left(
    coalesce(nullif(trim(p_reason), ''), 'cancelled'),
    120
  );
begin
  select * into v_order
  from public.orders
  where id = p_order_id
  for update;

  if not found then
    raise exception 'Order not found.' using errcode = 'P0002';
  end if;

  -- Already cancelled → never cancel again; keep existing row.
  if lower(coalesce(v_order.status, '')) = 'cancelled' then
    return v_order;
  end if;

  if lower(coalesce(v_order.status, '')) = 'delivered' then
    raise exception 'Delivered orders cannot be cancelled.'
      using errcode = 'P0001';
  end if;

  update public.orders
  set
    status = 'cancelled',
    cancel_reason = v_reason,
    payment_status = case
      when lower(coalesce(payment_status, '')) in (
        'refund_pending', 'refunded', 'refund_failed'
      ) then payment_status
      when lower(coalesce(payment_status, '')) = 'paid'
        and coalesce(nullif(trim(razorpay_payment_id), ''), '') <> ''
        then 'refund_pending'
      when lower(coalesce(payment_status, '')) = 'paid'
        then payment_status
      when lower(coalesce(payment_status, '')) in ('pending', 'failed')
        then 'failed'
      else payment_status
    end,
    driver_id = null,
    updated_at = now()
  where id = v_order.id
  returning * into v_order;

  if to_regclass('public.driver_order_alerts') is not null then
    update public.driver_order_alerts
    set status = 'expired',
        responded_at = coalesce(responded_at, now())
    where order_id = v_order.id
      and status in ('pending', 'accepted');
  end if;

  return v_order;
end;
$$;

revoke all on function public.finalize_order_cancellation(uuid, text) from public;
grant execute on function public.finalize_order_cancellation(uuid, text) to service_role;

-- ----------------------------------------------------------------------------
-- Customer cancel (idempotent if already cancelled)
-- ----------------------------------------------------------------------------
create or replace function public.cancel_customer_order(
  p_order_id uuid,
  p_reason text default 'cancelled_by_customer'
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid text := auth.uid()::text;
  v_order public.orders%rowtype;
begin
  if v_uid is null or v_uid = '' then
    raise exception 'Please log in.' using errcode = '28000';
  end if;

  select * into v_order
  from public.orders
  where id = p_order_id
  for update;

  if not found then
    raise exception 'Order not found.' using errcode = 'P0002';
  end if;

  if coalesce(v_order.user_id::text, '') is distinct from v_uid then
    raise exception 'Order not found.' using errcode = 'P0002';
  end if;

  -- Already cancelled → return as-is (no second cancel).
  if lower(coalesce(v_order.status, '')) = 'cancelled' then
    return to_jsonb(v_order);
  end if;

  if lower(coalesce(v_order.status, '')) in ('out_for_delivery', 'delivered') then
    raise exception 'Order already picked up and cannot be cancelled.'
      using errcode = 'P0001';
  end if;

  -- Once the store has accepted, customer cancel is not allowed.
  if lower(coalesce(v_order.store_status, 'pending')) = 'accepted' then
    raise exception 'Store has already accepted this order. It cannot be cancelled.'
      using errcode = 'P0001';
  end if;

  if lower(coalesce(v_order.status, '')) not in (
    'awaiting_payment', 'placed', 'preparing'
  ) then
    raise exception 'This order cannot be cancelled right now.'
      using errcode = 'P0001';
  end if;

  v_order := public.finalize_order_cancellation(
    p_order_id,
    coalesce(nullif(trim(p_reason), ''), 'cancelled_by_customer')
  );

  return to_jsonb(v_order);
end;
$$;

revoke all on function public.cancel_customer_order(uuid, text) from public;
grant execute on function public.cancel_customer_order(uuid, text) to authenticated;

-- ----------------------------------------------------------------------------
-- Edge Function helper: claim / list pending refunds (service role)
-- ----------------------------------------------------------------------------
create or replace function public.list_orders_needing_refund(p_limit int default 20)
returns setof public.orders
language plpgsql
security definer
set search_path = public
as $$
begin
  return query
  select *
  from public.orders o
  where lower(coalesce(o.status, '')) = 'cancelled'
    and lower(coalesce(o.payment_status, '')) = 'refund_pending'
    and coalesce(nullif(trim(o.razorpay_payment_id), ''), '') <> ''
    and coalesce(nullif(trim(o.razorpay_refund_id), ''), '') = ''
  order by o.updated_at asc
  limit greatest(1, least(coalesce(p_limit, 20), 100));
end;
$$;

revoke all on function public.list_orders_needing_refund(int) from public;
grant execute on function public.list_orders_needing_refund(int) to service_role;

-- Mark refund result (service role / edge only)
create or replace function public.mark_order_refund_result(
  p_order_id uuid,
  p_status text,
  p_razorpay_refund_id text default null,
  p_error text default null
)
returns public.orders
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.orders%rowtype;
  v_status text := lower(trim(coalesce(p_status, '')));
begin
  if v_status not in ('refund_pending', 'refunded', 'refund_failed') then
    raise exception 'Invalid refund status.' using errcode = '22023';
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'Order not found.' using errcode = 'P0002';
  end if;

  -- Idempotent success
  if lower(coalesce(v_order.payment_status, '')) = 'refunded'
     and v_status = 'refunded' then
    return v_order;
  end if;

  update public.orders
  set
    payment_status = v_status,
    razorpay_refund_id = coalesce(
      nullif(trim(p_razorpay_refund_id), ''),
      razorpay_refund_id
    ),
    refunded_at = case
      when v_status = 'refunded' then coalesce(refunded_at, now())
      else refunded_at
    end,
    refund_error = case
      when v_status = 'refunded' then null
      else left(nullif(trim(p_error), ''), 400)
    end,
    updated_at = now()
  where id = p_order_id
  returning * into v_order;

  return v_order;
end;
$$;

revoke all on function public.mark_order_refund_result(uuid, text, text, text) from public;
grant execute on function public.mark_order_refund_result(uuid, text, text, text) to service_role;

-- Refund Edge Function is invoked by:
--   • Flutter after customer cancel / when tracking sees refund_pending
--   • Cron / manual: POST refund-razorpay-payment { "process_pending": true }
--     with service role or x-sheetal-refund-key

drop trigger if exists orders_request_razorpay_refund on public.orders;
drop function if exists public.trg_request_razorpay_refund();

notify pgrst, 'reload schema';

commit;
