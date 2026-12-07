-- ============================================================================
-- CAR TOWING APP - Migration 202612060001
-- Razorpay Route Linked Accounts, Split Transfers (25%/75%), Gateway Fee
-- Transparency, Partial Refunds/Reversals & Daily Driver Settlements.
-- Strictly additive: preserves schema.sql, seed.sql, verification_tests.sql,
-- and 202612050001_pricing_payments_earnings.sql.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. ADDITIVE PLATFORM SETTINGS & PAYMENTS FEE/SETTLEMENT COLUMNS
-- ----------------------------------------------------------------------------
alter table public.platform_settings
  add column if not exists razorpay_route_enabled boolean not null default false,
  add column if not exists route_transfer_on_event text not null default 'booking_completed'
    check (route_transfer_on_event in ('payment_captured', 'booking_completed'));

alter table public.payments
  add column if not exists gateway_fee_paise integer not null default 0 check (gateway_fee_paise >= 0),
  add column if not exists gateway_tax_paise integer not null default 0 check (gateway_tax_paise >= 0),
  add column if not exists net_gateway_settlement_paise integer,
  add column if not exists razorpay_payment_method text,
  add column if not exists transfer_reversal_status text not null default 'none'
    check (transfer_reversal_status in ('none', 'initiated', 'processed', 'failed'));

-- ----------------------------------------------------------------------------
-- 2. DRIVER PAYOUT ACCOUNTS (Sensitive Bank & Razorpay Route Linked Account)
--    Strictly isolated from public/customer queries; no sensitive bank info
--    is exposed on public.drivers.
-- ----------------------------------------------------------------------------
create table if not exists public.driver_payout_accounts (
  id uuid primary key default gen_random_uuid(),
  driver_id uuid not null unique references public.drivers(id) on delete cascade,
  account_holder_name text not null,
  bank_name text,
  bank_account_last4 text not null check (length(bank_account_last4) = 4),
  ifsc_code text not null,
  beneficiary_email text not null,
  beneficiary_phone text not null,
  business_type text not null default 'individual',
  payout_consent_accepted boolean not null default false,
  payout_consent_at timestamptz,
  razorpay_linked_account_id text unique,
  razorpay_stakeholder_id text,
  razorpay_product_id text,
  kyc_status text not null default 'not_submitted'
    check (kyc_status in ('not_submitted', 'created', 'under_review', 'activated', 'needs_clarification', 'suspended')),
  payouts_enabled boolean not null default false,
  last_sync_error text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_driver_payout_accounts_kyc
  on public.driver_payout_accounts(kyc_status, payouts_enabled);

-- ----------------------------------------------------------------------------
-- 3. RAZORPAY ROUTE SPLIT TRANSFERS (Idempotent 75% Driver Share Ledger)
-- ----------------------------------------------------------------------------
create table if not exists public.razorpay_transfers (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references public.bookings(id) on delete restrict,
  payment_id uuid not null references public.payments(id) on delete restrict,
  driver_id uuid not null references public.drivers(id) on delete restrict,
  driver_payout_account_id uuid references public.driver_payout_accounts(id) on delete set null,
  earning_id uuid references public.driver_earnings(id) on delete set null,
  razorpay_payment_id text not null,
  razorpay_linked_account_id text not null,
  razorpay_transfer_id text unique,
  idempotency_key text not null unique,
  gross_amount_paise integer not null check (gross_amount_paise > 0),
  platform_commission_paise integer not null check (platform_commission_paise >= 0),
  transfer_amount_paise integer not null check (transfer_amount_paise > 0),
  currency text not null default 'INR' check (currency = 'INR'),
  transfer_status text not null default 'pending'
    check (transfer_status in ('pending', 'processing', 'processed', 'failed', 'reversed', 'on_hold')),
  settlement_status text not null default 'pending'
    check (settlement_status in ('pending', 'settled', 'failed', 'on_hold')),
  razorpay_settlement_id text,
  settled_at timestamptz,
  reversed_amount_paise integer not null default 0 check (reversed_amount_paise >= 0),
  reversal_reference text unique,
  failure_reason text,
  attempt_count integer not null default 1 check (attempt_count >= 1),
  initiated_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (payment_id, driver_id),
  check (platform_commission_paise + transfer_amount_paise = gross_amount_paise),
  check (reversed_amount_paise <= transfer_amount_paise)
);

create index if not exists idx_razorpay_transfers_driver
  on public.razorpay_transfers(driver_id, created_at desc);
create index if not exists idx_razorpay_transfers_status
  on public.razorpay_transfers(transfer_status, settlement_status);

-- ----------------------------------------------------------------------------
-- 4. DAILY DRIVER SETTLEMENTS & NON-DUPLICATING SETTLEMENT ITEMS
-- ----------------------------------------------------------------------------
create table if not exists public.driver_daily_settlements (
  id uuid primary key default gen_random_uuid(),
  settlement_date date not null,
  driver_id uuid not null references public.drivers(id) on delete restrict,
  total_completed_bookings integer not null default 0 check (total_completed_bookings >= 0),
  total_collected_fare_paise integer not null default 0 check (total_collected_fare_paise >= 0),
  platform_commission_paise integer not null default 0 check (platform_commission_paise >= 0),
  driver_share_paise integer not null default 0 check (driver_share_paise >= 0),
  transferred_paise integer not null default 0 check (transferred_paise >= 0),
  pending_settlement_paise integer not null default 0 check (pending_settlement_paise >= 0),
  failed_transfer_paise integer not null default 0 check (failed_transfer_paise >= 0),
  reversed_paise integer not null default 0 check (reversed_paise >= 0),
  settlement_status text not null default 'Pending'
    check (settlement_status in ('Pending', 'Processing', 'Paid', 'Failed', 'Reversed')),
  payout_reference text,
  bank_settled_at timestamptz,
  generated_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (settlement_date, driver_id),
  check (platform_commission_paise + driver_share_paise = total_collected_fare_paise)
);

create table if not exists public.driver_daily_settlement_items (
  id uuid primary key default gen_random_uuid(),
  settlement_id uuid not null references public.driver_daily_settlements(id) on delete cascade,
  booking_id uuid not null unique references public.bookings(id) on delete restrict,
  earning_id uuid not null unique references public.driver_earnings(id) on delete restrict,
  transfer_id uuid references public.razorpay_transfers(id) on delete set null,
  booking_fare_paise integer not null check (booking_fare_paise > 0),
  commission_paise integer not null check (commission_paise >= 0),
  driver_share_paise integer not null check (driver_share_paise >= 0),
  item_status text not null default 'Pending'
    check (item_status in ('Pending', 'Processing', 'Paid', 'Failed', 'Reversed')),
  created_at timestamptz not null default now(),
  check (commission_paise + driver_share_paise = booking_fare_paise)
);

create index if not exists idx_daily_settlements_driver_date
  on public.driver_daily_settlements(driver_id, settlement_date desc);

-- ----------------------------------------------------------------------------
-- 5. IMMUTABLE FINANCIAL AUDIT LOG (Pricing, Transfers, Refunds, Settlements)
-- ----------------------------------------------------------------------------
create table if not exists public.financial_audit_log (
  id uuid primary key default gen_random_uuid(),
  event_category text not null
    check (event_category in ('pricing', 'payment', 'commission', 'linked_account', 'transfer', 'refund', 'reversal', 'settlement')),
  entity_type text not null,
  entity_id uuid,
  actor_id uuid references public.profiles(id) on delete set null,
  actor_role text,
  summary text not null,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists idx_financial_audit_created
  on public.financial_audit_log(created_at desc);

-- ----------------------------------------------------------------------------
-- 6. RECONCILE TRANSFER -> DRIVER EARNINGS TRIGGER (Provider-confirmed only)
-- ----------------------------------------------------------------------------
create or replace function public.sync_earning_from_route_transfer()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if new.earning_id is null then
    return new;
  end if;

  if new.transfer_status = 'processed' and new.settlement_status = 'settled' then
    update public.driver_earnings
    set earning_status = 'paid_out',
        payout_status = 'completed',
        payout_reference = coalesce(new.razorpay_settlement_id, new.razorpay_transfer_id),
        paid_out_at = coalesce(new.settled_at, now()),
        updated_at = now()
    where id = new.earning_id
      and payout_status <> 'cancelled';
  elsif new.transfer_status in ('processing', 'processed') and new.settlement_status <> 'settled' then
    update public.driver_earnings
    set earning_status = 'payout_pending',
        payout_reference = coalesce(new.razorpay_transfer_id, payout_reference),
        updated_at = now()
    where id = new.earning_id
      and earning_status in ('payable', 'accrued_unpayable')
      and payout_status = 'pending';
  elsif new.transfer_status = 'reversed' then
    update public.driver_earnings
    set earning_status = 'voided',
        payout_status = 'cancelled',
        updated_at = now()
    where id = new.earning_id
      and payout_status <> 'completed';
  end if;

  return new;
end;
$$;

revoke all on function public.sync_earning_from_route_transfer() from public, anon, authenticated;

drop trigger if exists trg_sync_earning_from_route_transfer on public.razorpay_transfers;
create trigger trg_sync_earning_from_route_transfer
after insert or update of transfer_status, settlement_status, razorpay_settlement_id on public.razorpay_transfers
for each row
execute function public.sync_earning_from_route_transfer();

-- ----------------------------------------------------------------------------
-- 7. LEAST-PRIVILEGE GRANTS & NON-RECURSIVE RLS POLICIES
-- ----------------------------------------------------------------------------
revoke all on table
  public.driver_payout_accounts,
  public.razorpay_transfers,
  public.driver_daily_settlements,
  public.driver_daily_settlement_items,
  public.financial_audit_log
from public, anon, authenticated;

grant select on table public.driver_payout_accounts to authenticated;
grant select on table public.razorpay_transfers to authenticated;
grant select on table public.driver_daily_settlements to authenticated;
grant select on table public.driver_daily_settlement_items to authenticated;
grant select on table public.financial_audit_log to authenticated;

alter table public.driver_payout_accounts enable row level security;
alter table public.razorpay_transfers enable row level security;
alter table public.driver_daily_settlements enable row level security;
alter table public.driver_daily_settlement_items enable row level security;
alter table public.financial_audit_log enable row level security;

drop policy if exists "driver_payout_accounts_select_own_or_admin" on public.driver_payout_accounts;
create policy "driver_payout_accounts_select_own_or_admin"
  on public.driver_payout_accounts for select to authenticated
  using (
    public.is_admin()
    or exists (
      select 1 from public.drivers d
      where d.id = driver_payout_accounts.driver_id
        and d.user_id = auth.uid()
    )
  );

drop policy if exists "razorpay_transfers_select_own_or_admin" on public.razorpay_transfers;
create policy "razorpay_transfers_select_own_or_admin"
  on public.razorpay_transfers for select to authenticated
  using (
    public.is_admin()
    or driver_id = public.current_driver_id()
  );

drop policy if exists "daily_settlements_select_own_or_admin" on public.driver_daily_settlements;
create policy "daily_settlements_select_own_or_admin"
  on public.driver_daily_settlements for select to authenticated
  using (
    public.is_admin()
    or driver_id = public.current_driver_id()
  );

drop policy if exists "daily_settlement_items_select_own_or_admin" on public.driver_daily_settlement_items;
create policy "daily_settlement_items_select_own_or_admin"
  on public.driver_daily_settlement_items for select to authenticated
  using (
    public.is_admin()
    or exists (
      select 1 from public.driver_daily_settlements s
      where s.id = driver_daily_settlement_items.settlement_id
        and s.driver_id = public.current_driver_id()
    )
  );

drop policy if exists "financial_audit_admin_read" on public.financial_audit_log;
create policy "financial_audit_admin_read"
  on public.financial_audit_log for select to authenticated
  using (public.is_admin());
