-- ============================================================================
-- CAR TOWING APP - Migration 202612070001 (Self-Contained & Idempotent)
-- Admin Fixed Service Pricing (All Vehicle Types for Car Towing + Per-Service
-- Fixed Prices), Immutable Customer Bill Snapshots on Bookings, and
-- Non-Functional CASH/ONLINE Payment Selection (NOT_PAID / PAYMENT_PENDING).
-- Works cleanly whether run standalone on base schema.sql OR after 202612050001+.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 0. ENSURE CORE PRICING & SETTINGS TABLES EXIST ON BASE SCHEMA
-- ----------------------------------------------------------------------------
create table if not exists public.platform_settings (
  id boolean primary key default true check (id = true),
  commission_percent integer not null default 25
    check (commission_percent >= 0 and commission_percent <= 100),
  cash_enabled boolean not null default true,
  razorpay_enabled boolean not null default false,
  razorpay_route_enabled boolean not null default false,
  route_transfer_on_event text not null default 'booking_completed',
  currency text not null default 'INR' check (currency = 'INR'),
  quote_ttl_minutes integer not null default 15
    check (quote_ttl_minutes >= 1 and quote_ttl_minutes <= 120),
  audit_note text,
  updated_by uuid references public.profiles(id) on delete set null,
  updated_at timestamptz not null default now()
);

alter table public.platform_settings
  add column if not exists razorpay_route_enabled boolean not null default false,
  add column if not exists route_transfer_on_event text not null default 'booking_completed';

insert into public.platform_settings (
  id, commission_percent, cash_enabled, razorpay_enabled, razorpay_route_enabled,
  currency, quote_ttl_minutes, audit_note
)
values (
  true, 25, true, false, false,
  'INR', 15, 'Fixed pricing + non-functional Cash/Online selection mode'
)
on conflict (id) do nothing;

create table if not exists public.service_pricing (
  id uuid primary key default gen_random_uuid(),
  service_id uuid not null references public.services(id) on delete cascade,
  vehicle_category text not null,
  base_fare_paise integer not null check (base_fare_paise >= 0),
  included_distance_km integer not null default 0 check (included_distance_km >= 0 and included_distance_km <= 500),
  extra_per_km_paise integer not null default 0 check (extra_per_km_paise >= 0),
  minimum_fare_paise integer not null check (minimum_fare_paise >= base_fare_paise),
  waiting_free_minutes integer not null default 15 check (waiting_free_minutes >= 0 and waiting_free_minutes <= 240),
  waiting_charge_per_min_paise integer not null default 0 check (waiting_charge_per_min_paise >= 0),
  permitted_additional_charges jsonb not null default '[]'::jsonb
    check (jsonb_typeof(permitted_additional_charges) = 'array'),
  currency text not null default 'INR' check (currency = 'INR'),
  is_active boolean not null default false,
  effective_from timestamptz not null default now(),
  effective_until timestamptz null,
  version_number integer not null default 1 check (version_number >= 1),
  created_by uuid references public.profiles(id) on delete set null,
  updated_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (effective_until is null or effective_until > effective_from)
);

create index if not exists idx_service_pricing_lookup
  on public.service_pricing(service_id, vehicle_category, is_active, effective_from desc);

create or replace function public.guard_service_pricing_changes()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_conflict_id uuid;
begin
  if auth.uid() is not null and not public.is_admin() then
    raise exception 'Only active administrators can modify service pricing.';
  end if;

  if tg_op = 'INSERT' then
    new.created_by := coalesce(new.created_by, auth.uid());
    new.updated_by := coalesce(new.updated_by, auth.uid());
    new.created_at := now();
    new.updated_at := now();
  else
    if new.id is distinct from old.id
       or new.service_id is distinct from old.service_id
       or new.vehicle_category is distinct from old.vehicle_category then
      raise exception 'Pricing identity and target service/vehicle category cannot be changed.';
    end if;
    new.updated_by := coalesce(auth.uid(), new.updated_by);
    new.updated_at := now();
  end if;

  if new.is_active then
    select sp.id into v_conflict_id
    from public.service_pricing sp
    where sp.service_id = new.service_id
      and sp.vehicle_category = new.vehicle_category
      and sp.is_active = true
      and sp.id <> new.id
      and tstzrange(sp.effective_from, coalesce(sp.effective_until, 'infinity'::timestamptz), '[)')
          && tstzrange(new.effective_from, coalesce(new.effective_until, 'infinity'::timestamptz), '[)')
    limit 1;

    if v_conflict_id is not null then
      raise exception 'Overlapping active pricing configuration exists for this service and vehicle category (conflict id: %).', v_conflict_id;
    end if;
  end if;

  return new;
end;
$$;

revoke all on function public.guard_service_pricing_changes() from public, anon, authenticated;

drop trigger if exists trg_guard_service_pricing_changes on public.service_pricing;
create trigger trg_guard_service_pricing_changes
before insert or update on public.service_pricing
for each row
execute function public.guard_service_pricing_changes();

create or replace function public.admin_upsert_service_pricing(
  p_service_id uuid,
  p_vehicle_category text,
  p_base_fare_paise integer,
  p_included_distance_km integer,
  p_extra_per_km_paise integer,
  p_minimum_fare_paise integer,
  p_waiting_free_minutes integer default 15,
  p_waiting_charge_per_min_paise integer default 0,
  p_permitted_additional_charges jsonb default '[]'::jsonb,
  p_activate boolean default true
)
returns public.service_pricing
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_next_ver integer;
  v_created public.service_pricing;
begin
  if not public.is_admin() then
    raise exception 'Only active administrators can update pricing.';
  end if;

  if p_activate then
    update public.service_pricing
    set is_active = false,
        effective_until = coalesce(effective_until, now()),
        updated_by = auth.uid(),
        updated_at = now()
    where service_id = p_service_id
      and vehicle_category = p_vehicle_category
      and is_active = true;
  end if;

  select coalesce(max(version_number), 0) + 1
  into v_next_ver
  from public.service_pricing
  where service_id = p_service_id
    and vehicle_category = p_vehicle_category;

  insert into public.service_pricing (
    service_id, vehicle_category, base_fare_paise, included_distance_km,
    extra_per_km_paise, minimum_fare_paise, waiting_free_minutes,
    waiting_charge_per_min_paise, permitted_additional_charges,
    is_active, effective_from, version_number, created_by, updated_by
  ) values (
    p_service_id, p_vehicle_category, p_base_fare_paise, p_included_distance_km,
    p_extra_per_km_paise, greatest(p_minimum_fare_paise, p_base_fare_paise),
    p_waiting_free_minutes, p_waiting_charge_per_min_paise,
    coalesce(p_permitted_additional_charges, '[]'::jsonb),
    p_activate, now(), v_next_ver, auth.uid(), auth.uid()
  )
  returning * into v_created;

  return v_created;
end;
$$;

revoke all on function public.admin_upsert_service_pricing(uuid, text, integer, integer, integer, integer, integer, integer, jsonb, boolean) from public, anon;
grant execute on function public.admin_upsert_service_pricing(uuid, text, integer, integer, integer, integer, integer, integer, jsonb, boolean) to authenticated;

revoke all on table public.platform_settings, public.service_pricing from public, anon, authenticated;
grant select, update on table public.platform_settings to authenticated;
grant select, insert, update on table public.service_pricing to authenticated;

alter table public.platform_settings enable row level security;
alter table public.service_pricing enable row level security;

drop policy if exists "platform_settings_read_auth" on public.platform_settings;
create policy "platform_settings_read_auth"
  on public.platform_settings for select to authenticated using (true);

drop policy if exists "platform_settings_admin_update" on public.platform_settings;
create policy "platform_settings_admin_update"
  on public.platform_settings for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

drop policy if exists "service_pricing_read_auth" on public.service_pricing;
create policy "service_pricing_read_auth"
  on public.service_pricing for select to authenticated
  using (is_active = true or public.is_admin());

drop policy if exists "service_pricing_admin_insert" on public.service_pricing;
create policy "service_pricing_admin_insert"
  on public.service_pricing for insert to authenticated
  with check (public.is_admin());

drop policy if exists "service_pricing_admin_update" on public.service_pricing;
create policy "service_pricing_admin_update"
  on public.service_pricing for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- ----------------------------------------------------------------------------
-- 1. EXPAND VEHICLE CATEGORIES FOR CAR TOWING & FIXED NON-TOWING SERVICES
-- ----------------------------------------------------------------------------
alter table public.service_pricing
  drop constraint if exists service_pricing_vehicle_category_check;

alter table public.service_pricing
  add constraint service_pricing_vehicle_category_check
  check (
    vehicle_category in (
      'two_wheeler',
      'three_wheeler',
      'hatchback',
      'sedan',
      'car',
      'suv',
      'commercial',
      'fixed'
    )
  );

do $$
begin
  if to_regclass('public.booking_price_quotes') is not null then
    alter table public.booking_price_quotes
      drop constraint if exists booking_price_quotes_vehicle_category_check;

    alter table public.booking_price_quotes
      add constraint booking_price_quotes_vehicle_category_check
      check (
        vehicle_category in (
          'two_wheeler',
          'three_wheeler',
          'hatchback',
          'sedan',
          'car',
          'suv',
          'commercial',
          'fixed'
        )
      );
  end if;
end $$;

-- Seed fixed prices for existing Car Towing vehicle types (where missing)
insert into public.service_pricing (
  service_id, vehicle_category, base_fare_paise, included_distance_km,
  extra_per_km_paise, minimum_fare_paise, is_active, effective_from, version_number
)
select
  s.id,
  v.vehicle_category,
  v.base_fare_paise,
  0,
  0,
  v.base_fare_paise,
  true,
  now(),
  1
from (
  values
    ('two_wheeler',   39900),
    ('three_wheeler', 49900),
    ('hatchback',     69900),
    ('sedan',         79900),
    ('suv',           99900),
    ('commercial',   129900)
) as v(vehicle_category, base_fare_paise)
join public.services s on s.service_name = 'Car Towing'
where not exists (
  select 1 from public.service_pricing sp
  where sp.service_id = s.id
    and sp.vehicle_category = v.vehicle_category
);

-- Seed fixed prices for other existing non-towing services (where missing)
insert into public.service_pricing (
  service_id, vehicle_category, base_fare_paise, included_distance_km,
  extra_per_km_paise, minimum_fare_paise, is_active, effective_from, version_number
)
select
  s.id,
  'fixed',
  v.base_fare_paise,
  0,
  0,
  v.base_fare_paise,
  true,
  now(),
  1
from (
  values
    ('Accident Recovery',    149900),
    ('Breakdown Assistance',  39900),
    ('Battery Jump Start',    49900),
    ('Flat Tyre Assistance',  39900)
) as v(service_name, base_fare_paise)
join public.services s on s.service_name = v.service_name
where not exists (
  select 1 from public.service_pricing sp
  where sp.service_id = s.id
    and sp.vehicle_category = 'fixed'
);

-- ----------------------------------------------------------------------------
-- 2. IMMUTABLE BILL SNAPSHOT & UI-ONLY PAYMENT FIELDS ON BOOKINGS
-- ----------------------------------------------------------------------------
alter table public.bookings
  add column if not exists service_price_paise integer check (service_price_paise is null or service_price_paise >= 0),
  add column if not exists total_bill_paise integer check (total_bill_paise is null or total_bill_paise > 0),
  add column if not exists payment_method text check (payment_method is null or payment_method in ('CASH', 'ONLINE')),
  add column if not exists payment_status text check (payment_status is null or payment_status in ('NOT_PAID', 'PAYMENT_PENDING', 'PAID', 'FAILED')),
  add column if not exists bill_snapshot jsonb;

-- Keep Razorpay gateway & payouts OFF for non-functional UI selection phase
update public.platform_settings
set razorpay_enabled = false,
    razorpay_route_enabled = false,
    audit_note = coalesce(audit_note, '') || ' | Non-functional Cash/Online selection mode',
    updated_at = now()
where id = true;

-- Prevent Customers or Drivers from tampering with saved bill / payment snapshots
create or replace function public.guard_booking_bill_snapshot_updates()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if auth.uid() is null or public.is_admin() then
    return new;
  end if;

  if new.service_price_paise is distinct from old.service_price_paise
     or new.total_bill_paise is distinct from old.total_bill_paise
     or new.payment_method is distinct from old.payment_method
     or new.payment_status is distinct from old.payment_status
     or new.bill_snapshot is distinct from old.bill_snapshot then
    raise exception 'Saved booking bill and payment snapshot cannot be modified by Customer or Driver.';
  end if;

  return new;
end;
$$;

revoke all on function public.guard_booking_bill_snapshot_updates() from public, anon, authenticated;

drop trigger if exists trg_guard_booking_bill_snapshot on public.bookings;
create trigger trg_guard_booking_bill_snapshot
before update on public.bookings
for each row
execute function public.guard_booking_bill_snapshot_updates();

-- Update sync_financials_on_booking_update safely only when legacy 202612050001
-- financial tables exist (so standalone 202612070001 never fails on base schema)
do $$
begin
  if to_regclass('public.booking_price_quotes') is not null
     and to_regclass('public.payments') is not null
     and to_regclass('public.driver_earnings') is not null then
    execute $fn$
      create or replace function public.sync_financials_on_booking_update()
      returns trigger
      language plpgsql
      security definer
      set search_path = public, pg_temp
      as $inner$
      declare
        v_quote public.booking_price_quotes;
        v_payment public.payments;
        v_new_earning_status text;
        v_new_payout_status text;
      begin
        if new.bill_snapshot is not null and (new.bill_snapshot->>'mode') = 'ui_selection_only' then
          return new;
        end if;

        select * into v_quote from public.booking_price_quotes where booking_id = new.id;
        if not found then
          return new;
        end if;

        select * into v_payment from public.payments where booking_id = new.id;

        if new.driver_id is distinct from old.driver_id and v_payment.id is not null then
          update public.payments
          set driver_id = new.driver_id,
              updated_at = now()
          where id = v_payment.id;
        end if;

        if new.status = 'Completed' and old.status is distinct from 'Completed' and new.driver_id is not null then
          if v_quote.payment_method = 'razorpay' then
            v_new_earning_status := case
              when v_payment.payment_status = 'captured' and v_payment.razorpay_signature_verified = true
                then 'payable'
              else 'accrued_unpayable'
            end;
            v_new_payout_status := 'pending';

            insert into public.driver_earnings (
              booking_id, quote_id, driver_id, payment_method,
              gross_service_amount_paise, commission_amount_paise, net_driver_earning_paise,
              cash_collected_by_driver_paise, platform_commission_due_paise,
              earning_status, payout_status
            ) values (
              new.id, v_quote.id, new.driver_id, 'razorpay',
              v_quote.total_amount_paise, v_quote.platform_commission_paise, v_quote.driver_share_paise,
              0, 0,
              v_new_earning_status, v_new_payout_status
            )
            on conflict (booking_id) do nothing;
          end if;
        end if;

        return new;
      end;
      $inner$;
    $fn$;
  end if;
end $$;

-- ----------------------------------------------------------------------------
-- 3. TRUSTED RPC: CREATE BOOKING WITH IMMUTABLE ADMIN PRICE BILL & UI PAYMENT
-- ----------------------------------------------------------------------------
drop function if exists public.create_booking_with_bill(uuid, text, text, text, text, text, text);

create or replace function public.create_booking_with_bill(
  p_service_id uuid,
  p_vehicle_type text,
  p_car_model text,
  p_pickup_location text,
  p_drop_location text,
  p_estimated_distance text default null,
  p_payment_method text default 'CASH'
)
returns public.bookings
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_svc public.services;
  v_pricing public.service_pricing;
  v_vehicle_cat text;
  v_clean_method text := upper(trim(coalesce(p_payment_method, '')));
  v_payment_status text;
  v_service_price_paise integer;
  v_total_bill_paise integer;
  v_snapshot jsonb;
  v_created public.bookings;
begin
  if v_uid is null or not public.is_active_customer() then
    raise exception 'Only active signed-in customers can create bookings.';
  end if;

  if v_clean_method not in ('CASH', 'ONLINE') then
    raise exception 'Please select CASH or ONLINE payment method before confirming.';
  end if;

  select * into v_svc
  from public.services
  where id = p_service_id
    and is_active = true;

  if not found then
    raise exception 'Selected service is unavailable.';
  end if;

  v_vehicle_cat := case lower(trim(coalesce(p_vehicle_type, '')))
    when 'two wheeler' then 'two_wheeler'
    when 'two_wheeler' then 'two_wheeler'
    when 'three wheeler' then 'three_wheeler'
    when 'three_wheeler' then 'three_wheeler'
    when 'hatchback' then 'hatchback'
    when 'sedan' then 'sedan'
    when 'suv' then 'suv'
    when 'suv / crossover' then 'suv'
    when 'commercial vehicle' then 'commercial'
    when 'commercial' then 'commercial'
    when 'pickup / van' then 'commercial'
    when 'car' then 'car'
    else 'car'
  end;

  -- For Car Towing, match exact selected vehicle type first;
  -- for other services, resolve 'fixed' -> exact category -> 'car' active price.
  select sp.* into v_pricing
  from public.service_pricing sp
  where sp.service_id = v_svc.id
    and sp.is_active = true
    and (
      (lower(v_svc.service_name) like '%towing%' and sp.vehicle_category = v_vehicle_cat)
      or
      (lower(v_svc.service_name) not like '%towing%' and sp.vehicle_category in ('fixed', v_vehicle_cat, 'car'))
    )
  order by
    case
      when sp.vehicle_category = v_vehicle_cat then 0
      when sp.vehicle_category = 'fixed' then 1
      else 2
    end,
    sp.effective_from desc
  limit 1;

  if not found then
    raise exception 'Pricing is not configured yet for "%" (%). Please contact Administrator.', v_svc.service_name, p_vehicle_type;
  end if;

  v_service_price_paise := v_pricing.base_fare_paise;
  v_total_bill_paise := greatest(v_pricing.base_fare_paise, v_pricing.minimum_fare_paise);
  if v_total_bill_paise <= 0 then
    raise exception 'Configured service price must be greater than zero.';
  end if;

  v_payment_status := case
    when v_clean_method = 'CASH' then 'NOT_PAID'
    else 'PAYMENT_PENDING'
  end;

  v_snapshot := jsonb_build_object(
    'service_id', v_svc.id,
    'service_name', v_svc.service_name,
    'vehicle_type', p_vehicle_type,
    'vehicle_category', v_pricing.vehicle_category,
    'pricing_id', v_pricing.id,
    'pricing_version', v_pricing.version_number,
    'service_price_paise', v_service_price_paise,
    'total_bill_paise', v_total_bill_paise,
    'payment_method', v_clean_method,
    'payment_status', v_payment_status,
    'currency', 'INR',
    'mode', 'ui_selection_only',
    'captured_at', now()
  );

  insert into public.bookings (
    booking_code,
    customer_id,
    service_id,
    service,
    pickup_location,
    drop_location,
    vehicle_type,
    car_model,
    estimated_distance,
    status,
    service_price_paise,
    total_bill_paise,
    payment_method,
    payment_status,
    bill_snapshot
  ) values (
    'CTA-' || nextval('public.booking_code_seq'),
    v_uid,
    v_svc.id,
    v_svc.service_name,
    trim(p_pickup_location),
    trim(p_drop_location),
    trim(p_vehicle_type),
    trim(p_car_model),
    nullif(trim(coalesce(p_estimated_distance, '')), ''),
    'Pending',
    v_service_price_paise,
    v_total_bill_paise,
    v_clean_method,
    v_payment_status,
    v_snapshot
  )
  returning * into v_created;

  return v_created;
end;
$$;

revoke all on function public.create_booking_with_bill(uuid, text, text, text, text, text, text) from public, anon;
grant execute on function public.create_booking_with_bill(uuid, text, text, text, text, text, text) to authenticated;
