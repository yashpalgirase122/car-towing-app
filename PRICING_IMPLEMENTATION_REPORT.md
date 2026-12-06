# CAR TOWING APP — Pricing, Driver Earnings & Razorpay Implementation Report (Phase 1 & 2)

> **Execution Status**: **Phase 1 Inspection Complete — Awaiting Explicit Approval**.
> No existing source files (`index.html`, `app.js`, `styles.css`, `services/*`, `supabase/schema.sql`, `supabase/seed.sql`, `supabase/verification_tests.sql`, `supabase/config.js`) were modified, no SQL was executed against Supabase, and no Edge Functions were deployed.

---

## 1. Existing Database & Codebase Compatibility

### A. Verified Existing Schema ([supabase/schema.sql](./supabase/schema.sql) & [supabase/seed.sql](./supabase/seed.sql))
1. **`public.profiles`**: `id (uuid PK -> auth.users)`, `full_name (text)`, `phone (text unique)`, `email (text)`, `role ('customer' | 'driver' | 'admin')`, `account_status ('active' | 'suspended')`, `created_at`.
2. **`public.drivers`**: `id (uuid PK)`, `user_id (uuid unique -> profiles.id)`, `city`, `vehicle_type`, `vehicle_number`, `vehicle_capacity`, `photo_url`, `availability_status ('online' | 'offline')`, `verification_status ('pending' | 'approved' | 'rejected')`, `created_at`.
3. **`public.services`**: `id (uuid PK)`, `service_name (text unique not null)`, `description`, `eta_label`, `is_active (boolean)`, `created_at`.
   - Seeded by [supabase/seed.sql](./supabase/seed.sql): `Car Towing`, `Accident Recovery`, `Breakdown Assistance`, `Battery Jump Start`, and `Flat Tyre Assistance` (zero pricing columns exist currently).
4. **`public.bookings`**: `id (uuid PK)`, `booking_code (text unique not null)`, `customer_id (-> profiles.id)`, `driver_id (-> drivers.id)`, `service_id (-> services.id)`, `service (text)`, `pickup_location (text)`, `drop_location (text)`, `vehicle_type (text)`, `car_model (text)`, `estimated_distance (text)`, `status ('Pending' | 'Accepted' | 'Rejected' | 'In Progress' | 'Completed' | 'Cancelled')`, `created_at`, `updated_at`.
5. **`public.booking_status_history`**: Immutable status audit log populated by trigger `log_booking_status_change()`.
6. **`public.booking_driver_rejections`**: Per-driver rejection table (`unique (booking_id, driver_id)`) guarded by `guard_booking_rejection_insert()`.

### B. Existing Security Functions, Triggers & Client Modules Inspected
- **Security Helpers (`SECURITY DEFINER`, locked `search_path = public, pg_temp`)**: `public.is_admin()`, `public.is_active_customer()`, `public.current_driver_id()`, `public.is_online_approved_driver()`.
- **Triggers**: `handle_new_user()`, `guard_profile_changes()`, `guard_driver_changes()`, `prepare_booking_insert()`, `guard_booking_updates()`, `log_booking_status_change()`, `guard_booking_rejection_insert()`.
- **RPCs**: `accept_booking(uuid)` (`FOR UPDATE` + separate `READ COMMITTED` rejection check), `reject_booking(uuid, text)` (`FOR SHARE`).
- **Frontend & Routing**:
  - [services/booking-map.js](./services/booking-map.js) computes `route.distanceMeters`, `route.durationSeconds`, and `route.combinedText` via OSRM, and enforces Mumbai City / Navi Mumbai GeoJSON polygon checks on pickup coordinates.
  - [services/data-adapter.js](./services/data-adapter.js) and [services/supabase-client.js](./services/supabase-client.js) wrap auth, profile lookups, services, bookings, driver actions, and admin management.
  - [supabase/config.js](./supabase/config.js) uses `mode: 'supabase'` targeting `https://jwkfyahpczauvxofqsoj.supabase.co`.
  - Local CLI environment check: `npx` is present; neither `supabase` CLI nor `deno` is installed globally in `PATH`; no `supabase/migrations/` or `supabase/functions/` directories exist yet.

### C. Compatibility Summary
- All new financial and pricing tables (`platform_settings`, `platform_settings_audit`, `service_pricing`, `booking_price_quotes`, `payments`, `payment_webhook_events`, `driver_earnings`) can be added in a **standalone additive migration** (`supabase/migrations/202612050001_pricing_payments_earnings.sql`) with zero edits to `schema.sql`, `seed.sql`, or `verification_tests.sql`.
- `public.bookings` requires **no column alterations** and **no loosening of `guard_booking_updates()` or RLS policies**.

---

## 2. New Tables & Columns

All monetary values use **integer paise** (`1 INR = 100 paise`). No floating-point types are used for currency.

### 1. `public.platform_settings` *(singleton configuration)*
| Column | Type & Constraints | Purpose |
|---|---|---|
| `id` | `boolean primary key default true check (id = true)` | Enforces single active settings row |
| `commission_percent` | `integer not null default 25 check (0..100)` | Platform fee percentage (default 25%) |
| `cash_enabled` | `boolean not null default true` | Toggles Cash payment option |
| `razorpay_enabled` | `boolean not null default true` | Toggles Razorpay Online option (still requires secrets) |
| `currency` | `text not null default 'INR' check (currency = 'INR')` | Enforces INR currency |
| `quote_ttl_minutes` | `integer not null default 15 check (1..120)` | Quote validity window in minutes |
| `audit_note` | `text` | Admin change reason |
| `updated_by` | `uuid references public.profiles(id) on delete set null` | Last admin updater |
| `updated_at` | `timestamptz not null default now()` | Last modification timestamp |

### 2. `public.platform_settings_audit` *(append-only admin change log)*
| Column | Type & Constraints | Purpose |
|---|---|---|
| `id` | `uuid primary key default gen_random_uuid()` | Audit entry ID |
| `commission_percent`, `cash_enabled`, `razorpay_enabled`, `quote_ttl_minutes` | `integer` / `boolean` `not null` | Snapshot of changed settings |
| `audit_note` | `text` | Change justification |
| `changed_by` | `uuid references public.profiles(id) on delete set null` | Admin user ID |
| `changed_at` | `timestamptz not null default now()` | Audit timestamp |

### 3. `public.service_pricing` *(versioned per-service & vehicle category rates)*
| Column | Type & Constraints | Purpose |
|---|---|---|
| `id` | `uuid primary key default gen_random_uuid()` | Pricing configuration version ID |
| `service_id` | `uuid not null references public.services(id) on delete cascade` | Linked catalog service |
| `vehicle_category` | `text not null check (in ('car', 'suv', 'commercial'))` | Target pricing category |
| `base_fare_paise` | `integer not null check (>= 0)` | Initial base charge in paise |
| `included_distance_km` | `integer not null default 5 check (0..500)` | Distance covered by base fare |
| `extra_per_km_paise` | `integer not null default 0 check (>= 0)` | Per-km rate beyond included km |
| `minimum_fare_paise` | `integer not null check (>= base_fare_paise)` | Floor before approved extras |
| `waiting_free_minutes` | `integer not null default 15 check (0..240)` | Complimentary waiting allowance |
| `waiting_charge_per_min_paise` | `integer not null default 0 check (>= 0)` | Configurable waiting charge rate |
| `permitted_additional_charges` | `jsonb not null default '[]'::jsonb` *(array check)* | Approved add-on fee definitions |
| `currency` | `text not null default 'INR' check (currency = 'INR')` | INR currency check |
| `is_active` | `boolean not null default false` | Active flag (`SUV` & `Commercial` unconfigured until Admin sets them) |
| `effective_from` | `timestamptz not null default now()` | Schedule start |
| `effective_until` | `timestamptz null check (> effective_from)` | Schedule end (set when superseded) |
| `version_number` | `integer not null default 1 check (>= 1)` | Sequential version counter |
| `created_by`, `updated_by` | `uuid references public.profiles(id) on delete set null` | Admin audit actors |
| `created_at`, `updated_at` | `timestamptz not null default now()` | Audit timestamps |

### 4. `public.booking_price_quotes` *(immutable customer-accepted quote snapshot)*
| Column | Type & Constraints | Purpose |
|---|---|---|
| `id` | `uuid primary key default gen_random_uuid()` | Quote ID |
| `booking_id` | `uuid unique references public.bookings(id) on delete set null` | Null until confirmed/paid; unique 1:1 once booked |
| `customer_id` | `uuid not null references public.profiles(id) on delete restrict` | Quote owner |
| `service_id` | `uuid not null references public.services(id) on delete restrict` | Service snapshot key |
| `service_pricing_id` | `uuid not null references public.service_pricing(id) on delete restrict` | Exact pricing version used |
| `service_name_snapshot`, `vehicle_type_label`, `car_model`, `pickup_location`, `drop_location` | `text not null` | Immutable booking payload snapshot |
| `vehicle_category` | `text not null check (in ('car', 'suv', 'commercial'))` | Priced vehicle category |
| `pickup_lat`, `pickup_lng`, `drop_lat`, `drop_lng` | `numeric(9,6) not null` | Verified coordinates |
| `route_distance_meters`, `route_duration_seconds` | `integer not null` (`distance > 0`) | Server-verified OSRM metrics |
| `base_fare_paise`, `included_distance_km`, `extra_per_km_paise`, `minimum_fare_paise` | `integer not null check (>= 0)` | Rate terms frozen at quote time |
| `extra_distance_meters`, `extra_distance_charge_paise` | `integer not null check (>= 0)` | Billable extra distance breakdown |
| `approved_additional_charges_paise`, `additional_charges_detail` | `integer` / `jsonb` `not null` | Explicit customer-visible extras |
| `total_amount_paise` | `integer not null check (> 0)` | Final payable INR total |
| `commission_percent_snapshot`, `platform_commission_paise`, `driver_share_paise` | `integer not null` *(sum check = `total_amount_paise`)* | Frozen split (25% / 75%) |
| `currency` | `text not null default 'INR'` | INR currency |
| `payment_method` | `text not null check (in ('cash', 'razorpay'))` | Selected settlement method |
| `quote_status` | `text not null default 'pending_acceptance'` | `'pending_acceptance'`, `'accepted'`, `'expired'`, `'consumed'`, `'cancelled'` |
| `expires_at`, `accepted_at`, `created_at` | `timestamptz` | Expiry & customer consent timestamps |

### 5. `public.payments` & `public.payment_webhook_events`
- **`public.payments`**: `id`, `booking_id (unique -> bookings.id)`, `quote_id (not null unique -> booking_price_quotes.id)`, `customer_id (-> profiles.id)`, `driver_id (-> drivers.id)`, `payment_method ('cash' | 'razorpay')`, `amount_paise (> 0)`, `currency ('INR')`, `payment_status ('pending_cash' | 'cash_collected' | 'created' | 'authorized' | 'captured' | 'failed' | 'refund_pending' | 'partially_refunded' | 'refunded' | 'cancelled')`, `razorpay_order_id (unique)`, `razorpay_payment_id (unique)`, `razorpay_signature_verified (boolean)`, `refund_status ('none' | 'initiated' | 'processed' | 'failed')`, `refund_reference (unique)`, `refund_amount_paise`, `cash_collected_at`, `cash_reconciled_at`, `cash_reconciled_by`, `failure_reason`, `created_at`, `updated_at`.
- **`public.payment_webhook_events`**: `id`, `provider ('razorpay')`, `provider_event_id (unique not null)`, `event_type`, `razorpay_order_id`, `razorpay_payment_id`, `payload_hash`, `processed_at`.

### 6. `public.driver_earnings`
| Column | Type & Constraints | Purpose |
|---|---|---|
| `id` | `uuid primary key default gen_random_uuid()` | Ledger entry ID |
| `booking_id` | `uuid not null unique references public.bookings(id) on delete cascade` | One ledger row per completed booking |
| `quote_id` | `uuid not null unique references public.booking_price_quotes(id) on delete restrict` | Links to immutable quote |
| `driver_id` | `uuid not null references public.drivers(id) on delete restrict` | Earning recipient |
| `payment_method` | `text not null check (in ('cash', 'razorpay'))` | Settlement mode |
| `gross_service_amount_paise` | `integer not null check (> 0)` | Gross customer fare |
| `commission_amount_paise`, `net_driver_earning_paise` | `integer not null check (>= 0)` | Check: `commission + net = gross` |
| `cash_collected_by_driver_paise`, `platform_commission_due_paise` | `integer not null default 0` | Tracks cash collected & 25% due to platform |
| `earning_status` | `text not null` | `'accrued_unpayable'`, `'payable'`, `'cash_retained'`, `'payout_pending'`, `'paid_out'`, `'voided'` |
| `payout_status` | `text not null` | `'pending'`, `'completed'`, `'not_applicable'`, `'cancelled'` |
| `payout_reference`, `paid_out_at`, `created_at`, `updated_at` | `text` / `timestamptz` | Manual payout tracking reference |

---

## 3. Proposed Migration SQL

Planned destination file (Phase 3): `supabase/migrations/202612050001_pricing_payments_earnings.sql`

```sql
-- ============================================================================
-- CAR TOWING APP - Migration 202612050001
-- Pricing, Platform Settings, Booking Price Quotes, Payments & Driver Earnings
-- Strictly additive: does NOT modify schema.sql tables, triggers, or policies.
-- ============================================================================

-- 1. PLATFORM SETTINGS (Singleton Admin Configuration + Commission Snapshot)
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

-- 2. SERVICE PRICING (Integer Paise, Versioned, Non-Overlapping Active Windows)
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

-- 3. BOOKING PRICE QUOTES (Immutable Customer-Accepted Snapshot)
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

-- 4. PAYMENTS & WEBHOOK DEDUPLICATION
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

-- 5. DRIVER EARNINGS (Immutable Booking Financial Ledger)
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

-- 6. SERVER-SIDE FINANCIAL SYNCHRONIZATION TRIGGER ON BOOKINGS
-- No-op for bookings without a linked booking_price_quotes row.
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

-- 7. ADMIN RPCs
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

-- 8. GRANTS & RLS POLICIES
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

create policy "platform_settings_read_auth"
  on public.platform_settings for select to authenticated using (true);
create policy "platform_settings_admin_update"
  on public.platform_settings for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy "platform_settings_audit_admin_read"
  on public.platform_settings_audit for select to authenticated
  using (public.is_admin());

create policy "service_pricing_read_auth"
  on public.service_pricing for select to authenticated
  using (is_active = true or public.is_admin());
create policy "service_pricing_admin_insert"
  on public.service_pricing for insert to authenticated
  with check (public.is_admin());
create policy "service_pricing_admin_update"
  on public.service_pricing for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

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

create policy "payments_select_own_driver_admin"
  on public.payments for select to authenticated
  using (
    customer_id = auth.uid()
    or public.is_admin()
    or (driver_id is not null and driver_id = public.current_driver_id())
  );

create policy "driver_earnings_select_own_or_admin"
  on public.driver_earnings for select to authenticated
  using (
    driver_id = public.current_driver_id()
    or public.is_admin()
  );
```

---

## 4. RLS & Security Plan

1. **Least-Privilege Table ACLs**:
   - `anon` has **zero access** to all 7 financial tables.
   - `authenticated` has **`SELECT`-only** access to `booking_price_quotes`, `payments`, and `driver_earnings` (all writes occur exclusively via Edge Functions using `service_role` or `SECURITY DEFINER` database triggers/RPCs), and **zero access** to `payment_webhook_events`.
2. **Row Isolation**:
   - **Customer**: Reads only their own quotes (`customer_id = auth.uid()`) and their own payments. Cannot read other customers' quotes/payments or any `driver_earnings`.
   - **Driver**: Reads only quotes/payments for bookings where `driver_id = public.current_driver_id()`, and reads only their own `driver_earnings`.
   - **Admin (`public.is_admin()`)**: Full read access across pricing, quotes, payments, settings audit, and driver earnings; only active Admin accounts can mutate `service_pricing` / `platform_settings` or run `admin_mark_cash_reconciled()` / `admin_mark_earning_paid_out()`.
3. **Price Tampering Prevention**:
   - Server-side Edge Function recalculates distance via OSRM and fetches rates from `service_pricing` + `platform_settings`. Client-supplied fares, distances, commissions, or driver splits are never accepted.
   - Integer paise rounding rule:
     - `extra_distance_meters = max(0, route_distance_meters - included_distance_km * 1000)`
     - `extra_distance_charge_paise = Math.floor((extra_distance_meters * extra_per_km_paise + 500) / 1000)` *(half-up to nearest paise)*
     - `subtotal_paise = base_fare_paise + extra_distance_charge_paise`
     - `total_amount_paise = max(subtotal_paise, minimum_fare_paise) + approved_additional_charges_paise`
     - `platform_commission_paise = Math.floor((total_amount_paise * commission_percent) / 100)`
     - `driver_share_paise = total_amount_paise - platform_commission_paise`
4. **Hardened `SECURITY DEFINER` Functions**: All triggers and admin financial RPCs lock `search_path = public, pg_temp` and revoke execution from `public` and `anon`.

---

## 5. Razorpay Edge Functions Plan

All trusted payment & quote logic lives under `supabase/functions/` (Deno):

1. **`calculate-quote`** *(Customer JWT required)*
   - Validates `is_active_customer`, Mumbai City / Navi Mumbai pickup polygon, and calls OSRM (`router.project-osrm.org`) server-side (fails cleanly without inventing straight-line distances on OSRM error).
   - Queries active `service_pricing` matching `(service_id, vehicle_category)` and `platform_settings`. Fails with a clear message if no active pricing exists for that category (`SUV`/`Commercial vehicle` before Admin configures them).
   - Stores immutable snapshot in `booking_price_quotes` (`expires_at = now() + quote_ttl_minutes`) and returns quote breakdown + `onlinePaymentAvailable` boolean (true only if Razorpay test secrets are set and `platform_settings.razorpay_enabled = true`).
2. **`confirm-cash-booking`** *(Customer JWT required)*
   - Locks quote `FOR UPDATE`, verifies ownership, `quote_status in ('pending_acceptance','accepted')`, `expires_at > now()`, and `payment_method = 'cash'`.
   - Inserts `public.bookings` (`Pending`), links `booking_id` onto `booking_price_quotes` (`consumed`), and inserts `payments` (`pending_cash`).
3. **`create-razorpay-order`** *(Customer JWT required)*
   - Locks quote `FOR UPDATE`, checks `RAZORPAY_KEY_ID` & `RAZORPAY_KEY_SECRET` (returns unavailable if missing; never fakes success), calls Razorpay `POST /v1/orders` (`amount = total_amount_paise`, `currency = 'INR'`, `receipt = quote.id`), creates/reuses `payments` (`created`), and returns `{ keyId, orderId, amountPaise, currency }`.
4. **`verify-razorpay-payment`** *(Customer JWT required)*
   - Computes HMAC-SHA256 of `${razorpay_order_id}|${razorpay_payment_id}` using `RAZORPAY_KEY_SECRET` in constant-time compare, fetches payment from Razorpay API to confirm captured status, idempotently sets `payment_status = 'captured'` & `razorpay_signature_verified = true`, and atomically creates/links the `Pending` `bookings` row if not yet created by the webhook.
5. **`razorpay-webhook`** *(Public endpoint verified via `x-razorpay-signature`)*
   - Verifies raw-body HMAC-SHA256 using `RAZORPAY_WEBHOOK_SECRET`.
   - Inserts `x-razorpay-event-id` into `payment_webhook_events` (`UNIQUE` dedupe -> returns HTTP `200` on duplicate deliveries).
   - Handles `payment.captured` / `order.paid` (even if customer closed browser before `verify-razorpay-payment`), `payment.failed` (`payment_status = 'failed'`), `refund.created` / `refund.processed` (`refunded`, voids unpaid `driver_earnings`).
6. **`initiate-razorpay-refund`** *(Admin JWT required)*
   - Calls Razorpay `POST /v1/payments/{id}/refund` idempotently for eligible cancelled/uncompleted captured bookings and updates `refund_status`, `refund_reference`, and `driver_earnings` (`voided`).

---

## 6. Required Secrets & Test-Mode Setup

Configured exclusively in **Supabase Dashboard -> Project Settings -> Edge Functions -> Secrets** (never in `supabase/config.js`, `index.html`, or JS files):
- `RAZORPAY_KEY_ID` *(Test Mode key `rzp_test_...`; returned only by Edge Function at checkout time)*
- `RAZORPAY_KEY_SECRET` *(Test Mode secret — backend Edge Functions only)*
- `RAZORPAY_WEBHOOK_SECRET` *(Razorpay Webhook secret — `razorpay-webhook` only)*
- `SUPABASE_URL` & `SUPABASE_SERVICE_ROLE_KEY` *(built-in Edge Function environment variables)*

**Razorpay Test Dashboard Webhook Setup (Phase 3 post-deployment)**:
- Endpoint URL: `https://jwkfyahpczauvxofqsoj.supabase.co/functions/v1/razorpay-webhook`
- Subscribed events: `payment.captured`, `order.paid`, `payment.failed`, `refund.processed`.

---

## 7. Risks, Conflicts & Edge-Case Mitigations

| Risk / Conflict | Root Cause in Current App | Planned Mitigation |
|---|---|---|
| **Vehicle category mismatch** | `#vehicle-type-input` uses `Sedan`, `SUV / Crossover`, `Hatchback`, `Pickup / Van`, `Luxury / Sports`, while rates use `Car`, `SUV`, `Commercial vehicle`. | Update booking form to select explicit `Car`, `SUV`, `Commercial vehicle` pricing category while preserving `bookings.vehicle_type` column and historical labels. |
| **Unpaid Razorpay bookings appearing in driver queue** | `prepare_booking_insert()` sets `status = 'Pending'` immediately, making any inserted booking visible to online drivers (`accept_booking`). | Hold the booking draft in `booking_price_quotes` during Razorpay checkout and insert the `Pending` `bookings` row **only** after backend signature or webhook capture verification. |
| **Breaking existing `verification_tests.sql`** | Existing SQL tests create `bookings` directly without quotes. | `sync_financials_on_booking_update()` immediately exits cleanly (`RETURN NEW`) if no `booking_price_quotes` row references `new.id`. |
| **Browser OSRM tampering or failure** | Client knows `route.distanceMeters`. | `calculate-quote` re-queries OSRM server-side and returns an error if OSRM fails (no straight-line fallback). |
| **Browser closes right after Razorpay payment** | Frontend may miss `verify-razorpay-payment`. | `razorpay-webhook` handles `payment.captured` / `order.paid` idempotently and finalizes booking creation. |
| **Duplicate webhooks / retries** | Network retries re-deliver webhook payloads. | `payment_webhook_events.provider_event_id` unique key + `payments.razorpay_payment_id` unique key prevent duplicate charges/earnings/refunds. |
| **Cash vs Online payout confusion** | Cash is collected by driver in person; Razorpay is collected by platform. | Cash creates `earning_status = 'cash_retained'` + tracks `platform_commission_due_paise = 25%` until `admin_mark_cash_reconciled()`; Razorpay becomes `payable` only when `captured + verified + Completed`. |

---

## 8. Rollback Plan

Reverses all new pricing, payment, and earnings database objects without affecting existing `schema.sql` tables, triggers, or booking records:

```sql
drop trigger if exists trg_sync_financials_on_booking_update on public.bookings;
drop trigger if exists trg_log_platform_settings_audit on public.platform_settings;
drop trigger if exists trg_guard_service_pricing_changes on public.service_pricing;
drop trigger if exists trg_guard_service_pricing_delete on public.service_pricing;

drop function if exists public.sync_financials_on_booking_update();
drop function if exists public.log_platform_settings_audit();
drop function if exists public.guard_service_pricing_changes();
drop function if exists public.guard_service_pricing_delete();
drop function if exists public.admin_upsert_service_pricing(uuid, text, integer, integer, integer, integer, integer, integer, jsonb, boolean);
drop function if exists public.admin_mark_cash_reconciled(uuid);
drop function if exists public.admin_mark_earning_paid_out(uuid, text);

drop table if exists public.driver_earnings;
drop table if exists public.payment_webhook_events;
drop table if exists public.payments;
drop table if exists public.booking_price_quotes;
drop table if exists public.service_pricing;
drop table if exists public.platform_settings_audit;
drop table if exists public.platform_settings;
```

---

## 9. Phase 3 & Phase 4 Implementation Steps *(Pending Explicit Approval)*

1. **Create Versioned Migration File**: Write `supabase/migrations/202612050001_pricing_payments_earnings.sql` and a companion rollback script `supabase/migrations/202612050001_rollback.sql`. Do not modify `schema.sql`, `seed.sql`, or `verification_tests.sql`.
2. **Create Edge Functions**: Implement shared pricing/polygon helper + the 6 Edge Functions under `supabase/functions/` with Razorpay test-mode verification and fail-closed credential checks.
3. **Update Data Adapter & Client Layer**: Add paise formatting (`₹` INR), quote fetching, quote acceptance, Cash booking confirmation, Razorpay Checkout integration (`https://checkout.razorpay.com/v1/checkout.js`), driver earnings queries, and admin pricing/settlement APIs in [services/data-adapter.js](./services/data-adapter.js) and [services/supabase-client.js](./services/supabase-client.js).
4. **Update Frontend UI ([index.html](./index.html), [styles.css](./styles.css), [app.js](./app.js))**:
   - **Customer Booking**: Add `Car / SUV / Commercial vehicle` selector, fare quote breakdown card, quote expiry timer, Cash / Razorpay selector, explicit quote acceptance checkbox, and unavailable/retry error states while preserving clean `CAR TOWING APP` production branding.
   - **Driver Dashboard**: Replace placeholder trip counts with real INR Earnings view (today's earnings, total completed earnings, booking-wise 75%/25% ledger, Cash collected, Online payable, payout pending/completed).
   - **Admin Portal**: Add **Pricing Management** view (service/vehicle pricing CRUD with version history, waiting & permitted additional charge config, global commission % & audit log), plus payment reports, Razorpay refund action, Cash reconciliation button, and Driver Payout reference entry.
5. **Add Verification Tests**: Create isolated unit/integration checks covering formula math, integer paise rounding, missing SUV/Commercial rates, browser tampering, quote expiry, RLS isolation, Razorpay HMAC signature verification, duplicate webhook idempotency, refunds, Cash reconciliation, and regression of existing Auth/Booking flows.
6. **Deploy & Live Verify *(Only with Separate Approval)***: Execute migration SQL in Supabase, set Edge Function secrets (`RAZORPAY_KEY_ID`, `RAZORPAY_KEY_SECRET`, `RAZORPAY_WEBHOOK_SECRET`), deploy functions, register test webhook, and run live Razorpay test-mode end-to-end verification.
