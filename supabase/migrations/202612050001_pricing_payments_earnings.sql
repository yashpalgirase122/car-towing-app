-- ============================================================================
-- CAR TOWING APP - Migration 202612050001
-- Pricing, Platform Settings, Booking Price Quotes, Payments & Driver Earnings
-- Strictly additive: does NOT modify schema.sql, seed.sql, or verification_tests.sql.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. PLATFORM SETTINGS (Singleton Admin Configuration + Commission Audit)
-- ----------------------------------------------------------------------------
create table if not exists public.platform_settings (
  id boolean primary key default true check (id = true),
  commission_percent integer not null default 25
    check (commission_percent >= 0 and commission_percent <= 100),
  cash_enabled boolean not null default true,
  razorpay_enabled boolean not null default true,
  currency text not null default 'INR' check (currency = 'INR'),
  quote_ttl_minutes integer not null default 15
    check (quote_ttl_minutes >= 1 and quote_ttl_minutes <= 120),
  audit_note text,
  updated_by uuid references public.profiles(id) on delete set null,
  updated_at timestamptz not null default now()
);

create table if not exists public.platform_settings_audit (
  id uuid primary key default gen_random_uuid(),
  commission_percent integer not null,
  cash_enabled boolean not null,
  razorpay_enabled boolean not null,
  quote_ttl_minutes integer not null,
  audit_note text,
  changed_by uuid references public.profiles(id) on delete set null,
  changed_at timestamptz not null default now()
);

insert into public.platform_settings (id, commission_percent, cash_enabled, razorpay_enabled, currency, quote_ttl_minutes, audit_note)
values (true, 25, true, true, 'INR', 15, 'Initial production defaults')
on conflict (id) do nothing;

-- ----------------------------------------------------------------------------
-- 2. SERVICE PRICING (Integer Paise, Versioned, Non-Overlapping Active Windows)
-- ----------------------------------------------------------------------------
create table if not exists public.service_pricing (
  id uuid primary key default gen_random_uuid(),
  service_id uuid not null references public.services(id) on delete cascade,
  vehicle_category text not null check (vehicle_category in ('car', 'suv', 'commercial')),
  base_fare_paise integer not null check (base_fare_paise >= 0),
  included_distance_km integer not null default 5 check (included_distance_km >= 0 and included_distance_km <= 500),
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

create or replace function public.guard_service_pricing_delete()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  raise exception 'Service pricing versions cannot be deleted; deactivate or supersede them instead.';
end;
$$;

revoke all on function public.guard_service_pricing_delete() from public, anon, authenticated;

drop trigger if exists trg_guard_service_pricing_delete on public.service_pricing;
create trigger trg_guard_service_pricing_delete
before delete on public.service_pricing
for each row
execute function public.guard_service_pricing_delete();

-- Initial CAR rates ONLY (SUV & Commercial remain unconfigured until Admin sets them)
insert into public.service_pricing (
  service_id, vehicle_category, base_fare_paise, included_distance_km,
  extra_per_km_paise, minimum_fare_paise, is_active, effective_from, version_number
)
select
  s.id,
  'car',
  v.base_fare_paise,
  v.included_distance_km,
  v.extra_per_km_paise,
  v.base_fare_paise,
  true,
  now(),
  1
from (
  values
    ('Car Towing',           69900,  5, 2500),
    ('Accident Recovery',    149900, 5, 4000),
    ('Breakdown Assistance', 39900,  5, 2000),
    ('Battery Jump Start',   49900,  5, 2000),
    ('Flat Tyre Assistance', 39900,  5, 2000)
) as v(service_name, base_fare_paise, included_distance_km, extra_per_km_paise)
join public.services s on s.service_name = v.service_name
where not exists (
  select 1 from public.service_pricing sp
  where sp.service_id = s.id and sp.vehicle_category = 'car'
);

-- ----------------------------------------------------------------------------
-- 3. BOOKING PRICE QUOTES (Immutable Customer-Accepted Snapshot)
-- ----------------------------------------------------------------------------
create table if not exists public.booking_price_quotes (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid unique references public.bookings(id) on delete set null,
  customer_id uuid not null references public.profiles(id) on delete restrict,
  service_id uuid not null references public.services(id) on delete restrict,
  service_pricing_id uuid not null references public.service_pricing(id) on delete restrict,
  service_name_snapshot text not null,
  vehicle_category text not null check (vehicle_category in ('car', 'suv', 'commercial')),
  vehicle_type_label text not null,
  car_model text not null,
  pickup_location text not null,
  drop_location text not null,
  pickup_lat numeric(9,6) not null,
  pickup_lng numeric(9,6) not null,
  drop_lat numeric(9,6) not null,
  drop_lng numeric(9,6) not null,
  route_distance_meters integer not null check (route_distance_meters > 0),
  route_duration_seconds integer not null check (route_duration_seconds >= 0),
  base_fare_paise integer not null check (base_fare_paise >= 0),
  included_distance_km integer not null check (included_distance_km >= 0),
  extra_per_km_paise integer not null check (extra_per_km_paise >= 0),
  minimum_fare_paise integer not null check (minimum_fare_paise >= 0),
  extra_distance_meters integer not null check (extra_distance_meters >= 0),
  extra_distance_charge_paise integer not null check (extra_distance_charge_paise >= 0),
  approved_additional_charges_paise integer not null default 0 check (approved_additional_charges_paise >= 0),
  additional_charges_detail jsonb not null default '[]'::jsonb
    check (jsonb_typeof(additional_charges_detail) = 'array'),
  total_amount_paise integer not null check (total_amount_paise > 0),
  commission_percent_snapshot integer not null check (commission_percent_snapshot >= 0 and commission_percent_snapshot <= 100),
  platform_commission_paise integer not null check (platform_commission_paise >= 0),
  driver_share_paise integer not null check (driver_share_paise >= 0),
  currency text not null default 'INR' check (currency = 'INR'),
  payment_method text not null check (payment_method in ('cash', 'razorpay')),
  quote_status text not null default 'pending_acceptance'
    check (quote_status in ('pending_acceptance', 'accepted', 'expired', 'consumed', 'cancelled')),
  expires_at timestamptz not null,
  accepted_at timestamptz null,
  created_at timestamptz not null default now(),
  check (platform_commission_paise + driver_share_paise = total_amount_paise)
);

create index if not exists idx_quotes_customer_created
  on public.booking_price_quotes(customer_id, created_at desc);
create index if not exists idx_quotes_booking_id
  on public.booking_price_quotes(booking_id);

-- ----------------------------------------------------------------------------
-- 4. PAYMENTS & WEBHOOK DEDUPLICATION
-- ----------------------------------------------------------------------------
create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid unique references public.bookings(id) on delete set null,
  quote_id uuid not null unique references public.booking_price_quotes(id) on delete restrict,
  customer_id uuid not null references public.profiles(id) on delete restrict,
  driver_id uuid references public.drivers(id) on delete set null,
  payment_method text not null check (payment_method in ('cash', 'razorpay')),
  amount_paise integer not null check (amount_paise > 0),
  currency text not null default 'INR' check (currency = 'INR'),
  payment_status text not null default 'created'
    check (payment_status in (
      'pending_cash',
      'cash_collected',
      'created',
      'authorized',
      'captured',
      'failed',
      'refund_pending',
      'partially_refunded',
      'refunded',
      'cancelled'
    )),
  razorpay_order_id text unique,
  razorpay_payment_id text unique,
  razorpay_signature_verified boolean not null default false,
  refund_status text not null default 'none'
    check (refund_status in ('none', 'initiated', 'processed', 'failed')),
  refund_reference text unique,
  refund_amount_paise integer not null default 0
    check (refund_amount_paise >= 0 and refund_amount_paise <= amount_paise),
  cash_collected_at timestamptz null,
  cash_reconciled_at timestamptz null,
  cash_reconciled_by uuid references public.profiles(id) on delete set null,
  failure_reason text null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_payments_customer_created on public.payments(customer_id, created_at desc);
create index if not exists idx_payments_driver_id on public.payments(driver_id, created_at desc);
create index if not exists idx_payments_status on public.payments(payment_status, created_at desc);

create table if not exists public.payment_webhook_events (
  id uuid primary key default gen_random_uuid(),
  provider text not null default 'razorpay' check (provider = 'razorpay'),
  provider_event_id text not null unique,
  event_type text not null,
  razorpay_order_id text,
  razorpay_payment_id text,
  payload_hash text not null,
  processed_at timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- 5. DRIVER EARNINGS (Immutable Booking Financial Ledger)
-- ----------------------------------------------------------------------------
create table if not exists public.driver_earnings (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null unique references public.bookings(id) on delete cascade,
  quote_id uuid not null unique references public.booking_price_quotes(id) on delete restrict,
  driver_id uuid not null references public.drivers(id) on delete restrict,
  payment_method text not null check (payment_method in ('cash', 'razorpay')),
  gross_service_amount_paise integer not null check (gross_service_amount_paise > 0),
  commission_amount_paise integer not null check (commission_amount_paise >= 0),
  net_driver_earning_paise integer not null check (net_driver_earning_paise >= 0),
  cash_collected_by_driver_paise integer not null default 0 check (cash_collected_by_driver_paise >= 0),
  platform_commission_due_paise integer not null default 0 check (platform_commission_due_paise >= 0),
  earning_status text not null default 'accrued_unpayable'
    check (earning_status in ('accrued_unpayable', 'payable', 'cash_retained', 'payout_pending', 'paid_out', 'voided')),
  payout_status text not null default 'pending'
    check (payout_status in ('pending', 'completed', 'not_applicable', 'cancelled')),
  payout_reference text,
  paid_out_at timestamptz null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (commission_amount_paise + net_driver_earning_paise = gross_service_amount_paise)
);

create index if not exists idx_driver_earnings_driver_created
  on public.driver_earnings(driver_id, created_at desc);
create index if not exists idx_driver_earnings_payout
  on public.driver_earnings(payout_status, earning_status);

-- ----------------------------------------------------------------------------
-- 6. SERVER-SIDE FINANCIAL SYNCHRONIZATION TRIGGERS
--    Safe no-op for bookings without a linked booking_price_quotes row so
--    schema.sql and verification_tests.sql remain 100% unaffected.
-- ----------------------------------------------------------------------------
create or replace function public.sync_financials_on_booking_update()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_quote public.booking_price_quotes;
  v_payment public.payments;
  v_new_earning_status text;
  v_new_payout_status text;
begin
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
    if v_quote.payment_method = 'cash' then
      update public.payments
      set payment_status = 'cash_collected',
          cash_collected_at = coalesce(cash_collected_at, now()),
          driver_id = new.driver_id,
          updated_at = now()
      where id = v_payment.id
        and payment_status = 'pending_cash';

      insert into public.driver_earnings (
        booking_id, quote_id, driver_id, payment_method,
        gross_service_amount_paise, commission_amount_paise, net_driver_earning_paise,
        cash_collected_by_driver_paise, platform_commission_due_paise,
        earning_status, payout_status
      ) values (
        new.id, v_quote.id, new.driver_id, 'cash',
        v_quote.total_amount_paise, v_quote.platform_commission_paise, v_quote.driver_share_paise,
        v_quote.total_amount_paise, v_quote.platform_commission_paise,
        'cash_retained', 'not_applicable'
      )
      on conflict (booking_id) do nothing;
    else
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

  if new.status = 'Cancelled' and old.status is distinct from 'Cancelled' then
    if v_payment.id is not null and v_payment.payment_status = 'pending_cash' then
      update public.payments
      set payment_status = 'cancelled',
          updated_at = now()
      where id = v_payment.id;
    elsif v_payment.id is not null and v_payment.payment_status = 'captured' then
      update public.payments
      set payment_status = 'refund_pending',
          refund_status = 'initiated',
          updated_at = now()
      where id = v_payment.id
        and refund_status = 'none';
    end if;

    update public.driver_earnings
    set earning_status = 'voided',
        payout_status = 'cancelled',
        updated_at = now()
    where booking_id = new.id
      and payout_status <> 'completed';
  end if;

  return new;
end;
$$;

revoke all on function public.sync_financials_on_booking_update() from public, anon, authenticated;

drop trigger if exists trg_sync_financials_on_booking_update on public.bookings;
create trigger trg_sync_financials_on_booking_update
after update of status, driver_id on public.bookings
for each row
execute function public.sync_financials_on_booking_update();

-- Promote accrued earnings when delayed Razorpay capture arrives; void on refund.
create or replace function public.sync_earnings_on_payment_update()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if new.payment_method = 'razorpay'
     and new.payment_status = 'captured'
     and new.razorpay_signature_verified = true
     and new.booking_id is not null then
    update public.driver_earnings
    set earning_status = 'payable',
        updated_at = now()
    where booking_id = new.booking_id
      and earning_status = 'accrued_unpayable'
      and payout_status = 'pending';
  elsif new.payment_status in ('refund_pending', 'refunded', 'partially_refunded', 'failed', 'cancelled')
        and new.booking_id is not null then
    update public.driver_earnings
    set earning_status = 'voided',
        payout_status = 'cancelled',
        updated_at = now()
    where booking_id = new.booking_id
      and payout_status <> 'completed';
  end if;
  return new;
end;
$$;

revoke all on function public.sync_earnings_on_payment_update() from public, anon, authenticated;

drop trigger if exists trg_sync_earnings_on_payment_update on public.payments;
create trigger trg_sync_earnings_on_payment_update
after update of payment_status, razorpay_signature_verified on public.payments
for each row
execute function public.sync_earnings_on_payment_update();

create or replace function public.log_platform_settings_audit()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if auth.uid() is not null and not public.is_admin() then
    raise exception 'Only active administrators can modify platform settings.';
  end if;
  new.updated_by := coalesce(auth.uid(), new.updated_by);
  new.updated_at := now();
  insert into public.platform_settings_audit (
    commission_percent, cash_enabled, razorpay_enabled, quote_ttl_minutes, audit_note, changed_by
  ) values (
    new.commission_percent, new.cash_enabled, new.razorpay_enabled, new.quote_ttl_minutes, new.audit_note, new.updated_by
  );
  return new;
end;
$$;

revoke all on function public.log_platform_settings_audit() from public, anon, authenticated;

drop trigger if exists trg_log_platform_settings_audit on public.platform_settings;
create trigger trg_log_platform_settings_audit
before update on public.platform_settings
for each row
execute function public.log_platform_settings_audit();

-- ----------------------------------------------------------------------------
-- 7. ADMIN FINANCIAL & PRICING RPCs
-- ----------------------------------------------------------------------------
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

create or replace function public.admin_mark_cash_reconciled(p_payment_id uuid)
returns public.payments
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_pay public.payments;
begin
  if not public.is_admin() then
    raise exception 'Only active administrators can reconcile cash commissions.';
  end if;

  update public.payments
  set cash_reconciled_at = now(),
      cash_reconciled_by = auth.uid(),
      updated_at = now()
  where id = p_payment_id
    and payment_method = 'cash'
    and payment_status = 'cash_collected'
  returning * into v_pay;

  if not found then
    raise exception 'Cash payment not found or not yet collected.';
  end if;

  update public.driver_earnings
  set platform_commission_due_paise = 0,
      updated_at = now()
  where booking_id = v_pay.booking_id
    and payment_method = 'cash';

  return v_pay;
end;
$$;

revoke all on function public.admin_mark_cash_reconciled(uuid) from public, anon;
grant execute on function public.admin_mark_cash_reconciled(uuid) to authenticated;

create or replace function public.admin_mark_earning_paid_out(p_earning_id uuid, p_payout_reference text)
returns public.driver_earnings
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_ref text := nullif(trim(coalesce(p_payout_reference, '')), '');
  v_row public.driver_earnings;
begin
  if not public.is_admin() then
    raise exception 'Only active administrators can record driver payouts.';
  end if;
  if v_ref is null then
    raise exception 'Payout reference is required.';
  end if;

  update public.driver_earnings
  set earning_status = 'paid_out',
      payout_status = 'completed',
      payout_reference = v_ref,
      paid_out_at = now(),
      updated_at = now()
  where id = p_earning_id
    and payment_method = 'razorpay'
    and earning_status in ('payable', 'payout_pending')
    and payout_status = 'pending'
  returning * into v_row;

  if not found then
    raise exception 'Earning record is not eligible for payout (must be verified Razorpay completed job).';
  end if;

  return v_row;
end;
$$;

revoke all on function public.admin_mark_earning_paid_out(uuid, text) from public, anon;
grant execute on function public.admin_mark_earning_paid_out(uuid, text) to authenticated;

-- ----------------------------------------------------------------------------
-- 8. LEAST-PRIVILEGE TABLE GRANTS & RLS POLICIES
-- ----------------------------------------------------------------------------
revoke all on table
  public.platform_settings,
  public.platform_settings_audit,
  public.service_pricing,
  public.booking_price_quotes,
  public.payments,
  public.payment_webhook_events,
  public.driver_earnings
from public, anon, authenticated;

grant select on table public.platform_settings to authenticated;
grant update on table public.platform_settings to authenticated;
grant select on table public.platform_settings_audit to authenticated;
grant select, insert, update on table public.service_pricing to authenticated;
grant select on table public.booking_price_quotes to authenticated;
grant select on table public.payments to authenticated;
grant select on table public.driver_earnings to authenticated;

alter table public.platform_settings enable row level security;
alter table public.platform_settings_audit enable row level security;
alter table public.service_pricing enable row level security;
alter table public.booking_price_quotes enable row level security;
alter table public.payments enable row level security;
alter table public.payment_webhook_events enable row level security;
alter table public.driver_earnings enable row level security;

drop policy if exists "platform_settings_read_auth" on public.platform_settings;
create policy "platform_settings_read_auth"
  on public.platform_settings for select to authenticated using (true);

drop policy if exists "platform_settings_admin_update" on public.platform_settings;
create policy "platform_settings_admin_update"
  on public.platform_settings for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

drop policy if exists "platform_settings_audit_admin_read" on public.platform_settings_audit;
create policy "platform_settings_audit_admin_read"
  on public.platform_settings_audit for select to authenticated
  using (public.is_admin());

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

drop policy if exists "quotes_select_own_driver_admin" on public.booking_price_quotes;
create policy "quotes_select_own_driver_admin"
  on public.booking_price_quotes for select to authenticated
  using (
    customer_id = auth.uid()
    or public.is_admin()
    or exists (
      select 1 from public.bookings b
      where b.id = booking_price_quotes.booking_id
        and b.driver_id = public.current_driver_id()
    )
  );

drop policy if exists "payments_select_own_driver_admin" on public.payments;
create policy "payments_select_own_driver_admin"
  on public.payments for select to authenticated
  using (
    customer_id = auth.uid()
    or public.is_admin()
    or (driver_id is not null and driver_id = public.current_driver_id())
  );

drop policy if exists "driver_earnings_select_own_or_admin" on public.driver_earnings;
create policy "driver_earnings_select_own_or_admin"
  on public.driver_earnings for select to authenticated
  using (
    driver_id = public.current_driver_id()
    or public.is_admin()
  );
