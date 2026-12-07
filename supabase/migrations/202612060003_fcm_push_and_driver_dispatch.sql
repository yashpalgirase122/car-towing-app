-- ============================================================================
-- CAR TOWING APP - Migration 202612060003
-- Driver Live Proximity Coordinates, Secure FCM Device Tokens Registry,
-- Deduplicated Booking Push Notification Log, and Location Update RPC.
-- Strictly additive: preserves schema.sql, seed.sql, and existing RLS.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. ADDITIVE DRIVER LIVE LOCATION COLUMNS FOR NEARBY DISPATCH
-- ----------------------------------------------------------------------------
alter table public.drivers
  add column if not exists current_lat double precision,
  add column if not exists current_lng double precision,
  add column if not exists last_location_at timestamptz;

create index if not exists idx_drivers_online_approved_loc
  on public.drivers(verification_status, availability_status, last_location_at desc);

-- Secure RPC allowing only active approved drivers to publish GPS coordinates
create or replace function public.update_my_driver_location(
  p_lat double precision,
  p_lng double precision
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_driver_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Authentication required.';
  end if;
  if p_lat is null or p_lng is null or p_lat < -90 or p_lat > 90 or p_lng < -180 or p_lng > 180 then
    raise exception 'Invalid GPS coordinates.';
  end if;

  v_driver_id := public.current_driver_id();
  if v_driver_id is null then
    raise exception 'Only approved active drivers can update dispatch coordinates.';
  end if;

  update public.drivers
  set current_lat = round(p_lat::numeric, 6)::double precision,
      current_lng = round(p_lng::numeric, 6)::double precision,
      last_location_at = now()
  where id = v_driver_id;
end;
$$;

revoke all on function public.update_my_driver_location(double precision, double precision) from public, anon;
grant execute on function public.update_my_driver_location(double precision, double precision) to authenticated;

-- ----------------------------------------------------------------------------
-- 2. SECURE FCM DEVICE PUSH TOKENS REGISTRY
-- ----------------------------------------------------------------------------
create table if not exists public.user_push_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  driver_id uuid references public.drivers(id) on delete cascade,
  role text not null check (role in ('customer', 'driver', 'admin')),
  platform text not null default 'android' check (platform in ('android', 'ios', 'web')),
  fcm_token text not null unique,
  is_active boolean not null default true,
  last_seen_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_user_push_tokens_user
  on public.user_push_tokens(user_id, is_active);
create index if not exists idx_user_push_tokens_driver
  on public.user_push_tokens(driver_id, is_active);

-- ----------------------------------------------------------------------------
-- 3. IDEMPOTENT BOOKING NOTIFICATION DISPATCH LOG
-- ----------------------------------------------------------------------------
create table if not exists public.booking_notifications_log (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references public.bookings(id) on delete cascade,
  recipient_user_id uuid not null references public.profiles(id) on delete cascade,
  recipient_role text not null check (recipient_role in ('customer', 'driver', 'admin')),
  event_type text not null
    check (event_type in ('new_booking', 'driver_assigned', 'booking_taken', 'booking_cancelled')),
  title text not null,
  body text not null,
  payload jsonb not null default '{}'::jsonb,
  delivery_status text not null default 'queued'
    check (delivery_status in ('queued', 'sent', 'skipped_no_token', 'skipped_unconfigured', 'failed')),
  provider_message_id text,
  error_message text,
  created_at timestamptz not null default now(),
  unique (booking_id, recipient_user_id, event_type)
);

create index if not exists idx_booking_notifications_recipient
  on public.booking_notifications_log(recipient_user_id, created_at desc);
create index if not exists idx_booking_notifications_booking
  on public.booking_notifications_log(booking_id, event_type);

-- ----------------------------------------------------------------------------
-- 4. LEAST-PRIVILEGE GRANTS & STRICT RLS POLICIES
-- ----------------------------------------------------------------------------
revoke all on table public.user_push_tokens, public.booking_notifications_log from public, anon, authenticated;

grant select, insert, update, delete on table public.user_push_tokens to authenticated;
grant select on table public.booking_notifications_log to authenticated;

alter table public.user_push_tokens enable row level security;
alter table public.booking_notifications_log enable row level security;

drop policy if exists "user_push_tokens_own_crud" on public.user_push_tokens;
create policy "user_push_tokens_own_crud"
  on public.user_push_tokens for all to authenticated
  using (auth.uid() = user_id or public.is_admin())
  with check (auth.uid() = user_id);

drop policy if exists "booking_notifications_select_own_or_admin" on public.booking_notifications_log;
create policy "booking_notifications_select_own_or_admin"
  on public.booking_notifications_log for select to authenticated
  using (auth.uid() = recipient_user_id or public.is_admin());

drop policy if exists "online_drivers_select_pending_quotes" on public.booking_price_quotes;
create policy "online_drivers_select_pending_quotes"
  on public.booking_price_quotes for select to authenticated
  using (
    public.is_online_approved_driver()
    and booking_id is not null
    and exists (
      select 1 from public.bookings b
      where b.id = booking_price_quotes.booking_id
        and b.status = 'Pending'
        and b.driver_id is null
    )
  );
