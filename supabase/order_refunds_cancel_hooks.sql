-- Patch automatic cancel paths to use finalize_order_cancellation
-- (sets refund_pending when paid). Run AFTER order_refunds.sql.
-- Safe to re-run.

begin;

-- Partner search timeout (customer-facing RPC) — preserve auth rules, refund on cancel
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

  if v_order.user_id::text is distinct from auth.uid()::text then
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
      'cancel_reason', v_order.cancel_reason,
      'payment_status', v_order.payment_status
    );
  end if;

  if lower(coalesce(v_order.status, '')) = 'cancelled' then
    return jsonb_build_object(
      'ok', true,
      'phase', 'cancelled',
      'status', 'cancelled',
      'cancel_reason', coalesce(v_order.cancel_reason, 'cancelled'),
      'payment_status', v_order.payment_status
    );
  end if;

  if lower(v_order.status) is distinct from 'placed' then
    return jsonb_build_object(
      'ok', true,
      'phase', 'assigned',
      'status', v_order.status,
      'payment_status', v_order.payment_status
    );
  end if;

  v_deadline := coalesce(v_order.partner_deadline_at, now() + interval '5 minutes');
  v_age_sec := 300 - extract(epoch from (v_deadline - now()));
  if v_age_sec < 0 then v_age_sec := 0; end if;

  if now() >= v_deadline then
    v_order := public.finalize_order_cancellation(p_order_id, 'no_driver_available');
    return jsonb_build_object(
      'ok', true,
      'phase', 'cancelled',
      'status', 'cancelled',
      'cancel_reason', 'no_driver_available',
      'payment_status', v_order.payment_status,
      'message', 'No delivery partner was available. Please try again.'
    );
  end if;

  if v_age_sec >= 120 and coalesce(v_order.partner_search_rounds, 0) < 1 then
    if to_regprocedure('public.rebroadcast_order_offers(uuid, integer)') is not null then
      v_rebroadcasted := public.rebroadcast_order_offers(p_order_id, 15);
    end if;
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

-- Internal cron version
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

  if lower(coalesce(v_order.status, '')) = 'cancelled' then
    return jsonb_build_object(
      'ok', true,
      'phase', 'cancelled',
      'status', 'cancelled',
      'cancel_reason', v_order.cancel_reason,
      'payment_status', v_order.payment_status
    );
  end if;

  if v_order.driver_id is not null or lower(v_order.status) is distinct from 'placed' then
    return jsonb_build_object(
      'ok', true,
      'phase', 'assigned',
      'status', v_order.status,
      'cancel_reason', v_order.cancel_reason
    );
  end if;

  v_deadline := coalesce(v_order.partner_deadline_at, now() + interval '5 minutes');
  v_age_sec := 300 - extract(epoch from (v_deadline - now()));
  if v_age_sec < 0 then v_age_sec := 0; end if;

  if now() >= v_deadline then
    v_order := public.finalize_order_cancellation(p_order_id, 'no_driver_available');
    return jsonb_build_object(
      'ok', true,
      'phase', 'cancelled',
      'status', 'cancelled',
      'cancel_reason', 'no_driver_available',
      'payment_status', v_order.payment_status
    );
  end if;

  if v_age_sec >= 120 and coalesce(v_order.partner_search_rounds, 0) < 1 then
    if to_regprocedure('public.rebroadcast_order_offers(uuid, integer)') is not null then
      v_rebroadcasted := public.rebroadcast_order_offers(p_order_id, 15);
    end if;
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
    'rebroadcasted', v_rebroadcasted
  );
end;
$$;

-- Store timeout: cancel with refund queue
create or replace function public.process_store_timeouts(p_warehouse_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.orders%rowtype;
  v_auto boolean;
  v_accepted int := 0;
  v_cancelled int := 0;
  v_order_num text;
  v_cancelled_order public.orders%rowtype;
begin
  for v_order in
    select *
    from public.orders o
    where lower(coalesce(o.store_status, 'pending')) = 'pending'
      and lower(coalesce(o.status, '')) = 'placed'
      and o.driver_id is null
      and o.warehouse_id is not null
      and o.store_assigned_at <= now() - interval '60 seconds'
      and (p_warehouse_id is null or o.warehouse_id = p_warehouse_id)
    order by o.store_assigned_at
    for update skip locked
  loop
    select coalesce(w.auto_accept, false) into v_auto
    from public.warehouses w
    where w.id = v_order.warehouse_id;

    v_order_num := coalesce(v_order.order_number, left(v_order.id::text, 8));

    if v_auto then
      update public.orders
      set store_status = 'accepted',
          store_responded_at = now(),
          store_reject_reason = null,
          updated_at = now()
      where id = v_order.id;

      insert into public.order_notifications (
        order_id, warehouse_id, recipient_role, event_type, title, body
      ) values
      (
        v_order.id, v_order.warehouse_id, 'admin', 'store_accepted',
        'Store Auto-Accepted #' || v_order_num,
        coalesce(v_order.warehouse_name, 'Store') ||
        ' auto-accepted order #' || v_order_num || ' after 60 seconds.'
      );

      v_accepted := v_accepted + 1;
      continue;
    end if;

    update public.orders
    set store_status = 'rejected',
        store_responded_at = now(),
        store_reject_reason = 'No response within 60 seconds',
        updated_at = now()
    where id = v_order.id;

    v_cancelled_order := public.finalize_order_cancellation(
      v_order.id,
      'store_no_response'
    );

    insert into public.order_notifications (
      order_id, warehouse_id, recipient_role, event_type, title, body
    ) values
    (
      v_order.id, v_order.warehouse_id, 'customer', 'order_cancelled',
      'Order #' || v_order_num || ' Cancelled',
      'Sorry — the store did not accept your order in time. Your order has been cancelled.' ||
      case
        when lower(coalesce(v_cancelled_order.payment_status, '')) in ('refund_pending', 'refunded')
          then ' Refund to your original payment method has been started.'
        else ''
      end
    ),
    (
      v_order.id, v_order.warehouse_id, 'admin', 'order_cancelled',
      'Order #' || v_order_num || ' Cancelled',
      coalesce(v_order.warehouse_name, 'Store') ||
      ' did not respond in 60 seconds. Order cancelled (auto-accept off).'
    ),
    (
      v_order.id, v_order.warehouse_id, 'store', 'order_cancelled',
      'Order #' || v_order_num || ' Auto-Cancelled',
      'No Accept within 60 seconds. Order cancelled for the customer.'
    );

    v_cancelled := v_cancelled + 1;
  end loop;

  return jsonb_build_object(
    'ok', true,
    'accepted', v_accepted,
    'cancelled', v_cancelled,
    'reassigned', 0
  );
end;
$$;

revoke all on function public.process_store_timeouts(uuid) from public, anon, authenticated;


-- Store reject → cancel with refund queue (canonical store_login version)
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

  -- Already cancelled: never cancel again.
  if lower(coalesce(v_order.status, '')) = 'cancelled' then
    return jsonb_build_object(
      'ok', true,
      'action', 'already_cancelled',
      'order', to_jsonb(v_order)
    );
  end if;

  if lower(coalesce(v_order.status, '')) = 'delivered' then
    raise exception 'Order is already delivered.' using errcode = 'P0001';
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
      updated_at = now()
  where id = v_order.id;

  v_order := public.finalize_order_cancellation(v_order.id, 'rejected_by_store');

  return jsonb_build_object(
    'ok', true,
    'action', 'rejected',
    'order', to_jsonb(v_order)
  );
end;
$$;


notify pgrst, 'reload schema';

commit;
