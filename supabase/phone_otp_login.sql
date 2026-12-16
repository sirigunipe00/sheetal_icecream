-- Sheetal Mart: Blinkit-style mobile OTP login + delivery confirmation PIN.
-- Run this once in Supabase → SQL Editor.
--
-- Adds:
--   1) public.login_otps          — short-lived SMS OTP rows (service_role only)
--   2) profiles.delivery_pin      — unique 4-digit code (set on first login)
--   3) public.ensure_my_delivery_pin() — returns/creates pin for signed-in user

-------------------------------------------------------------------------------
-- Login OTPs (never readable by clients)
-------------------------------------------------------------------------------

create table if not exists public.login_otps (
  id uuid primary key default gen_random_uuid(),
  phone text not null,
  otp_hash text not null,
  attempts int not null default 0,
  expires_at timestamptz not null,
  consumed_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists login_otps_phone_created_idx
  on public.login_otps (phone, created_at desc);

alter table public.login_otps enable row level security;

revoke all on table public.login_otps from anon, authenticated;
grant all on table public.login_otps to service_role;

-------------------------------------------------------------------------------
-- Delivery confirmation PIN on profiles
-------------------------------------------------------------------------------

alter table public.profiles
  add column if not exists delivery_pin text;

create unique index if not exists profiles_delivery_pin_uidx
  on public.profiles (delivery_pin)
  where delivery_pin is not null;

comment on column public.profiles.delivery_pin is
  '4-digit code customer tells delivery agent at handover. Set once on first OTP login.';

create or replace function private.guard_profile_update()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if (select auth.uid()) is null or private.is_admin() then
    return new;
  end if;

  if new.id is distinct from old.id
     or new.role is distinct from old.role
     or new.status is distinct from old.status
     or new.phone is distinct from old.phone
     or new.email is distinct from old.email
     or new.delivery_pin is distinct from old.delivery_pin
     or new.created_at is distinct from old.created_at then
    raise exception 'Only your name can be changed here.' using errcode = '42501';
  end if;

  return new;
end;
$$;

create or replace function private.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_phone text;
begin
  v_phone := nullif(new.phone, '');
  if v_phone is null then
    v_phone := nullif(new.raw_user_meta_data ->> 'phone', '');
  end if;

  insert into public.profiles (id, phone, email, full_name)
  values (
    new.id,
    v_phone,
    nullif(new.email, ''),
    nullif(new.raw_user_meta_data ->> 'full_name', '')
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

-------------------------------------------------------------------------------
-- Ensure signed-in customer has a unique 4-digit delivery PIN
-------------------------------------------------------------------------------

create or replace function public.ensure_my_delivery_pin()
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_pin text;
  v_try int := 0;
begin
  if v_uid is null then
    raise exception 'Not signed in' using errcode = '42501';
  end if;

  select delivery_pin into v_pin
  from public.profiles
  where id = v_uid;

  if v_pin is not null and length(trim(v_pin)) = 4 then
    return v_pin;
  end if;

  insert into public.profiles (id)
  values (v_uid)
  on conflict (id) do nothing;

  loop
    v_try := v_try + 1;
    v_pin := lpad((1000 + floor(random() * 9000)::int)::text, 4, '0');
    begin
      update public.profiles
         set delivery_pin = v_pin,
             updated_at = now()
       where id = v_uid
         and (delivery_pin is null or length(trim(delivery_pin)) <> 4);
      if found then
        return v_pin;
      end if;
      select delivery_pin into v_pin from public.profiles where id = v_uid;
      if v_pin is not null and length(trim(v_pin)) = 4 then
        return v_pin;
      end if;
    exception
      when unique_violation then
        null;
    end;
    exit when v_try >= 40;
  end loop;

  raise exception 'Could not allocate delivery pin';
end;
$$;

revoke all on function public.ensure_my_delivery_pin() from public;
grant execute on function public.ensure_my_delivery_pin() to authenticated;
