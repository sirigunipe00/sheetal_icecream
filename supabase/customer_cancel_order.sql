-- Customer can cancel an order before it is picked up (out_for_delivery).
-- Allowed statuses: awaiting_payment, placed, preparing
-- Note: orders.user_id is TEXT in this project — compare as text, not uuid.
-- Run once in Supabase SQL editor. Safe to re-run.

drop function if exists public.cancel_customer_order(uuid, text);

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

  if lower(coalesce(v_order.status, '')) = 'cancelled' then
    return to_jsonb(v_order);
  end if;

  -- Block once partner has picked up (on the way) or delivered.
  if lower(coalesce(v_order.status, '')) in ('out_for_delivery', 'delivered') then
    raise exception 'Order already picked up and cannot be cancelled.'
      using errcode = 'P0001';
  end if;

  if lower(coalesce(v_order.status, '')) not in (
    'awaiting_payment', 'placed', 'preparing'
  ) then
    raise exception 'This order cannot be cancelled right now.'
      using errcode = 'P0001';
  end if;

  update public.orders
  set
    status = 'cancelled',
    cancel_reason = left(
      coalesce(nullif(trim(p_reason), ''), 'cancelled_by_customer'),
      120
    ),
    payment_status = case
      when lower(coalesce(payment_status, '')) = 'paid' then payment_status
      else 'failed'
    end,
    driver_id = null,
    updated_at = now()
  where id = v_order.id
  returning * into v_order;

  -- Expire pending partner alerts so the offer disappears.
  if to_regclass('public.driver_order_alerts') is not null then
    update public.driver_order_alerts
    set status = 'expired',
        responded_at = now()
    where order_id = v_order.id
      and status in ('pending', 'accepted');
  end if;

  return to_jsonb(v_order);
end;
$$;

revoke all on function public.cancel_customer_order(uuid, text) from public;
grant execute on function public.cancel_customer_order(uuid, text) to authenticated;

notify pgrst, 'reload schema';
