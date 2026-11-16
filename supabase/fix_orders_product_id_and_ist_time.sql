-- =============================================================================
-- 1) Fix product_id = 0 (Tender Coconut looks "unsaved" in order items)
-- 2) Store order created_at / updated_at as India local wall-clock time
-- Run once in Supabase SQL Editor.
-- =============================================================================

begin;

-- ---------------------------------------------------------------------------
-- A. Reassign products.id = 0 → next free positive id
-- ---------------------------------------------------------------------------
do $$
declare
  new_id bigint;
  pname text;
  pprice numeric;
  pimage text;
  pcat text;
begin
  if not exists (select 1 from public.products where id = 0) then
    raise notice 'No product with id=0 — skip renumber';
  else
    select coalesce(max(id), 0) + 1 into new_id from public.products;
    select name, price, image_url, category
      into pname, pprice, pimage, pcat
    from public.products
    where id = 0;

    raise notice 'Renumbering product id 0 (%) → %', pname, new_id;

    insert into public.products (id, name, price, image_url, category)
    values (new_id, pname, pprice, pimage, pcat);

    -- Copy optional columns when present
    begin
      update public.products p
      set unit = s.unit,
          description = s.description,
          is_new = s.is_new,
          is_active = s.is_active,
          stock_qty = s.stock_qty,
          best_seller_rank = s.best_seller_rank
      from public.products s
      where p.id = new_id and s.id = 0;
    exception when undefined_column then
      null;
    end;

    begin
      update public.product_variants set product_id = new_id where product_id = 0;
    exception when undefined_table then null;
    end;

    begin
      update public.cart_items set product_id = new_id where product_id = 0;
    exception when undefined_table then null;
    end;

    begin
      update public.wishlist_items set product_id = new_id where product_id = 0;
    exception when undefined_table then null;
    end;

    begin
      update public.order_items set product_id = new_id where product_id = 0;
    exception when undefined_table then null;
    end;

    -- Patch product_id inside orders.items JSONB
    update public.orders o
    set items = (
      select coalesce(jsonb_agg(
        case
          when (elem->>'product_id') in ('0', '0.0')
            then elem || jsonb_build_object('product_id', new_id)
          else elem
        end
      ), '[]'::jsonb)
      from jsonb_array_elements(coalesce(o.items, '[]'::jsonb)) as elem
    );

    delete from public.products where id = 0;
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- B. Store created_at / updated_at as Asia/Kolkata wall-clock (no UTC shift)
--    After this, 12:04 PM IST is stored/shown as 12:04, not 06:34 UTC.
-- ---------------------------------------------------------------------------
alter table public.orders
  alter column created_at type timestamp without time zone
  using (timezone('Asia/Kolkata', created_at::timestamptz));

alter table public.orders
  alter column updated_at type timestamp without time zone
  using (timezone('Asia/Kolkata', updated_at::timestamptz));

alter table public.orders
  alter column created_at set default (timezone('Asia/Kolkata', now()));

alter table public.orders
  alter column updated_at set default (timezone('Asia/Kolkata', now()));

commit;

-- Checks
select id, name
from public.products
where name ilike '%tender coconut%'
limit 5;

select order_number,
       created_at,
       updated_at,
       items -> 0 ->> 'product_id' as first_product_id,
       items -> 0 ->> 'product_name' as first_product_name
from public.orders
order by created_at desc
limit 5;
