-- ============================================================================
-- CAR TOWING APP - Migration 202612060002
-- Compliant Driver Aadhaar KYC Metadata, Bank/UPI Verification Status,
-- Preferred Payout Method, and Platform 25% Commission Settlement Tracking.
-- Strictly additive: never stores Aadhaar numbers, OTPs, or biometrics.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. DRIVER IDENTITY VERIFICATION (UIDAI/DigiLocker Hosted KYC Reference Only)
-- ----------------------------------------------------------------------------
create table if not exists public.driver_kyc_verifications (
  id uuid primary key default gen_random_uuid(),
  driver_id uuid not null unique references public.drivers(id) on delete cascade,
  provider text not null default 'authorized_aadhaar_kyc',
  kyc_reference_id text unique,
  verification_status text not null default 'not_started'
    check (verification_status in ('not_started', 'pending', 'verified', 'failed')),
  consent_accepted boolean not null default false,
  consent_at timestamptz,
  failure_reason text,
  verified_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_driver_kyc_status
  on public.driver_kyc_verifications(verification_status);

-- ----------------------------------------------------------------------------
-- 2. EXTEND DRIVER PAYOUT ACCOUNTS WITH BANK/UPI STATUS & PREFERENCE
-- ----------------------------------------------------------------------------
alter table public.driver_payout_accounts
  add column if not exists bank_verification_status text not null default 'not_submitted'
    check (bank_verification_status in ('not_submitted', 'pending', 'verified', 'failed')),
  add column if not exists upi_id text,
  add column if not exists upi_verification_status text not null default 'not_submitted'
    check (upi_verification_status in ('not_submitted', 'pending', 'verified', 'failed', 'unsupported')),
  add column if not exists upi_supported_for_route boolean not null default false,
  add column if not exists preferred_payout_method text not null default 'bank_account'
    check (preferred_payout_method in ('bank_account', 'upi')),
  add column if not exists bank_verification_reference text,
  add column if not exists upi_verification_reference text;

-- ----------------------------------------------------------------------------
-- 3. PLATFORM 25% COMMISSION SETTLEMENTS (Razorpay -> Platform Registered Bank)
-- ----------------------------------------------------------------------------
create table if not exists public.platform_settlements (
  id uuid primary key default gen_random_uuid(),
  razorpay_settlement_id text not null unique,
  amount_paise integer not null check (amount_paise >= 0),
  fees_paise integer not null default 0 check (fees_paise >= 0),
  tax_paise integer not null default 0 check (tax_paise >= 0),
  settlement_status text not null default 'created'
    check (settlement_status in ('created', 'processed', 'failed')),
  utr text,
  settled_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_platform_settlements_settled_at
  on public.platform_settlements(settled_at desc);

-- ----------------------------------------------------------------------------
-- 4. EXPAND AUDIT LOG CATEGORIES FOR KYC, BANK & UPI VERIFICATIONS
-- ----------------------------------------------------------------------------
alter table public.financial_audit_log
  drop constraint if exists financial_audit_log_event_category_check;

alter table public.financial_audit_log
  add constraint financial_audit_log_event_category_check
  check (
    event_category in (
      'pricing',
      'payment',
      'commission',
      'linked_account',
      'transfer',
      'refund',
      'reversal',
      'settlement',
      'kyc',
      'bank_verification',
      'upi_verification',
      'platform_settlement'
    )
  );

-- ----------------------------------------------------------------------------
-- 5. STRICT RLS POLICIES FOR NEW TABLES
-- ----------------------------------------------------------------------------
revoke all on table
  public.driver_kyc_verifications,
  public.platform_settlements
from public, anon, authenticated;

grant select on table public.driver_kyc_verifications to authenticated;
grant select on table public.platform_settlements to authenticated;

alter table public.driver_kyc_verifications enable row level security;
alter table public.platform_settlements enable row level security;

drop policy if exists "driver_kyc_select_own_or_admin" on public.driver_kyc_verifications;
create policy "driver_kyc_select_own_or_admin"
  on public.driver_kyc_verifications for select to authenticated
  using (
    public.is_admin()
    or driver_id = public.current_driver_id()
  );

drop policy if exists "platform_settlements_select_admin" on public.platform_settlements;
create policy "platform_settlements_select_admin"
  on public.platform_settlements for select to authenticated
  using (public.is_admin());
