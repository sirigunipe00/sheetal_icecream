-- Block customer cancel after the store accepts the order.
-- Safe to re-run. Run in Supabase SQL editor.

begin;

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

notify pgrst, 'reload schema';

commit;
