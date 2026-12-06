-- ============================================================================
-- CAR TOWING APP - Hardened Supabase PostgreSQL Schema, Auth, Triggers & RLS
-- ============================================================================
-- Target: Fresh Supabase PostgreSQL project (Free Tier compatible).
-- Note on existing databases: `CREATE TABLE IF NOT EXISTS` does NOT alter
-- columns or constraints on pre-existing tables. See SUPABASE_SETUP.md for
-- migration/ALTER TABLE instructions if upgrading an older database.
-- ============================================================================

create extension if not exists "pgcrypto";

-- ============================================================================
-- 1. PROFILES TABLE (extends auth.users)
-- ============================================================================
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null,
  phone text unique,
  email text,
  role text not null default 'customer'
    check (role in ('customer', 'driver', 'admin')),
  account_status text not null default 'active'
    check (account_status in ('active', 'suspended')),
  created_at timestamptz not null default now()
);

-- ============================================================================
-- 2. DRIVERS TABLE (Towing Partners)
-- ============================================================================
create table if not exists public.drivers (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references public.profiles(id) on delete cascade,
  city text not null,
  vehicle_type text not null,
  vehicle_number text not null,
  vehicle_capacity text not null,
  photo_url text,
  availability_status text not null default 'offline'
    check (availability_status in ('online', 'offline')),
  verification_status text not null default 'pending'
    check (verification_status in ('pending', 'approved', 'rejected')),
  created_at timestamptz not null default now()
);

-- ============================================================================
-- 3. SERVICES TABLE (Admin-managed Towing & Roadside Catalog)
-- ============================================================================
create table if not exists public.services (
  id uuid primary key default gen_random_uuid(),
  service_name text unique not null,
  description text not null,
  eta_label text not null default '15-20 min',
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

-- ============================================================================
-- 4. BOOKINGS TABLE (Unified Customer / Driver / Admin Bookings)
-- ============================================================================
create table if not exists public.bookings (
  id uuid primary key default gen_random_uuid(),
  booking_code text unique not null,
  customer_id uuid not null references public.profiles(id) on delete restrict,
  driver_id uuid references public.drivers(id) on delete set null,
  service_id uuid references public.services(id) on delete set null,
  service text not null,
  pickup_location text not null,
  drop_location text not null,
  vehicle_type text not null,
  car_model text not null,
  estimated_distance text,
  status text not null default 'Pending'
    check (status in ('Pending', 'Accepted', 'Rejected', 'In Progress', 'Completed', 'Cancelled')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ============================================================================
-- 5. BOOKING STATUS HISTORY TABLE (Immutable Audit Trail)
-- ============================================================================
create table if not exists public.booking_status_history (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references public.bookings(id) on delete cascade,
  previous_status text
    check (previous_status is null or previous_status in ('Pending', 'Accepted', 'Rejected', 'In Progress', 'Completed', 'Cancelled')),
  new_status text not null
    check (new_status in ('Pending', 'Accepted', 'Rejected', 'In Progress', 'Completed', 'Cancelled')),
  changed_by uuid references public.profiles(id) on delete set null,
  changed_by_role text,
  note text,
  changed_at timestamptz not null default now()
);

-- ============================================================================
-- 6. BOOKING DRIVER REJECTIONS TABLE (Per-Driver Rejection Tracking)
-- ============================================================================
create table if not exists public.booking_driver_rejections (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references public.bookings(id) on delete cascade,
  driver_id uuid not null references public.drivers(id) on delete cascade,
  rejection_reason text,
  rejected_at timestamptz not null default now(),
  unique (booking_id, driver_id)
);

-- ============================================================================
-- INDEXES
-- ============================================================================
create index if not exists idx_profiles_role on public.profiles(role, account_status);
create index if not exists idx_drivers_user_id on public.drivers(user_id);
create index if not exists idx_drivers_verification on public.drivers(verification_status, availability_status);
create index if not exists idx_bookings_customer_id on public.bookings(customer_id, created_at desc);
create index if not exists idx_bookings_driver_id on public.bookings(driver_id, created_at desc);
create index if not exists idx_bookings_status on public.bookings(status, created_at desc);
create index if not exists idx_booking_history_booking_id on public.booking_status_history(booking_id, changed_at asc);
create index if not exists idx_bdr_driver_booking on public.booking_driver_rejections(driver_id, booking_id);
create index if not exists idx_bdr_booking_rejected_at on public.booking_driver_rejections(booking_id, rejected_at desc);

-- ============================================================================
-- SECURITY HELPER FUNCTIONS (SECURITY DEFINER + locked search_path)
-- Avoids self-referential RLS recursion in policies.
-- ============================================================================
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.profiles
    where id = auth.uid()
      and role = 'admin'
      and account_status = 'active'
  );
$$;

create or replace function public.is_active_customer()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.profiles
    where id = auth.uid()
      and role = 'customer'
      and account_status = 'active'
  );
$$;

create or replace function public.current_driver_id()
returns uuid
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select d.id
  from public.drivers d
  join public.profiles p on p.id = d.user_id
  where d.user_id = auth.uid()
    and p.role = 'driver'
    and p.account_status = 'active'
    and d.verification_status = 'approved'
  limit 1;
$$;

create or replace function public.is_online_approved_driver()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.drivers d
    join public.profiles p on p.id = d.user_id
    where d.user_id = auth.uid()
      and p.role = 'driver'
      and p.account_status = 'active'
      and d.verification_status = 'approved'
      and d.availability_status = 'online'
  );
$$;

revoke all on function public.is_admin() from public, anon;
revoke all on function public.is_active_customer() from public, anon;
revoke all on function public.current_driver_id() from public, anon;
revoke all on function public.is_online_approved_driver() from public, anon;
grant execute on function public.is_admin() to authenticated;
grant execute on function public.is_active_customer() to authenticated;
grant execute on function public.current_driver_id() to authenticated;
grant execute on function public.is_online_approved_driver() to authenticated;

-- ============================================================================
-- SUPABASE AUTH SIGNUP PROFILE PROVISIONING (Safe Role & Status Defaults)
-- ============================================================================
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_requested_role text;
  v_full_name text;
  v_phone text;
begin
  -- Never trust user metadata for admin privileges; only 'customer' or 'driver' allowed.
  v_requested_role := lower(trim(coalesce(new.raw_user_meta_data->>'role', 'customer')));
  if v_requested_role not in ('customer', 'driver') then
    v_requested_role := 'customer';
  end if;

  v_full_name := coalesce(
    nullif(trim(new.raw_user_meta_data->>'full_name'), ''),
    nullif(split_part(coalesce(new.email, ''), '@', 1), ''),
    'User'
  );

  v_phone := nullif(trim(coalesce(new.raw_user_meta_data->>'phone', new.phone, '')), '');

  insert into public.profiles (id, full_name, phone, email, role, account_status)
  values (new.id, v_full_name, v_phone, new.email, v_requested_role, 'active')
  on conflict (id) do nothing;

  return new;
end;
$$;

revoke all on function public.handle_new_user() from public, anon, authenticated;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row
execute function public.handle_new_user();

-- ============================================================================
-- TRIGGERS: Immutability, Role Protection, Atomic Booking Flow & Audit Log
-- ============================================================================

-- 1) Protect profiles from privilege escalation (role/account_status tampering)
create or replace function public.guard_profile_changes()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if tg_op = 'INSERT' then
    if auth.uid() is not null and not public.is_admin() then
      if new.id is distinct from auth.uid() then
        raise exception 'Cannot create a profile for another user.';
      end if;
      if new.role not in ('customer', 'driver') then
        raise exception 'Self-registration only permits customer or driver roles.';
      end if;
      new.account_status := 'active';
      new.created_at := now();
    end if;
    return new;
  end if;

  if tg_op = 'UPDATE' then
    -- Client sessions (auth.uid() is not null) cannot promote anyone to admin via API.
    if auth.uid() is not null then
      if not public.is_admin() then
        if new.id is distinct from old.id then
          raise exception 'Profile ID cannot be changed.';
        end if;
        if new.role is distinct from old.role then
          raise exception 'You are not allowed to change your account role.';
        end if;
        if new.account_status is distinct from old.account_status then
          raise exception 'You are not allowed to change your account status.';
        end if;
        if new.created_at is distinct from old.created_at then
          raise exception 'created_at is immutable.';
        end if;
      elsif new.role = 'admin' and old.role is distinct from 'admin' then
        raise exception 'Admin role must be granted directly via SQL Editor or server migration.';
      end if;
    end if;

    -- Automatically force driver offline if account is suspended or role leaves 'driver'.
    if new.account_status <> 'active' or new.role <> 'driver' then
      update public.drivers
      set availability_status = 'offline'
      where user_id = new.id
        and availability_status <> 'offline';
    end if;

    return new;
  end if;

  return new;
end;
$$;

revoke all on function public.guard_profile_changes() from public, anon, authenticated;

drop trigger if exists trg_guard_profile_updates on public.profiles;
drop trigger if exists trg_guard_profile_changes on public.profiles;
create trigger trg_guard_profile_changes
before insert or update on public.profiles
for each row
execute function public.guard_profile_changes();

-- 2) Protect drivers from self-approval & require active driver profile role
create or replace function public.guard_driver_changes()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_profile_role text;
  v_account_status text;
begin
  select role, account_status
  into v_profile_role, v_account_status
  from public.profiles
  where id = new.user_id;

  if tg_op = 'INSERT' then
    if v_profile_role is distinct from 'driver' then
      raise exception 'Only profiles with role = driver can register a driver record.';
    end if;
    if v_account_status is distinct from 'active' then
      raise exception 'Suspended accounts cannot register a driver record.';
    end if;
    if auth.uid() is not null and not public.is_admin() then
      new.verification_status := 'pending';
      new.availability_status := 'offline';
      new.created_at := now();
    elsif new.verification_status <> 'approved' then
      new.availability_status := 'offline';
    end if;
    return new;
  end if;

  if tg_op = 'UPDATE' then
    if auth.uid() is not null and not public.is_admin() then
      if new.id is distinct from old.id or new.user_id is distinct from old.user_id then
        raise exception 'Driver identity fields cannot be modified.';
      end if;
      if new.verification_status is distinct from old.verification_status then
        raise exception 'Drivers cannot approve or reject their own verification status.';
      end if;
      if new.created_at is distinct from old.created_at then
        raise exception 'created_at is immutable.';
      end if;
      -- Unapproved, suspended, or non-driver accounts cannot go online.
      if new.availability_status = 'online'
         and (old.verification_status <> 'approved' or v_account_status is distinct from 'active' or v_profile_role is distinct from 'driver') then
        raise exception 'Only approved active drivers can go online.';
      end if;
    end if;

    -- Keep rejected, pending, or suspended drivers offline even after admin edits.
    if new.verification_status <> 'approved' or v_account_status is distinct from 'active' or v_profile_role is distinct from 'driver' then
      new.availability_status := 'offline';
    end if;

    return new;
  end if;

  return new;
end;
$$;

revoke all on function public.guard_driver_changes() from public, anon, authenticated;

drop trigger if exists trg_guard_driver_changes on public.drivers;
create trigger trg_guard_driver_changes
before insert or update on public.drivers
for each row
execute function public.guard_driver_changes();

-- 3) Booking code sequence & trigger (sequence locked down; trigger runs SECURITY DEFINER)
create sequence if not exists public.booking_code_seq start 4830;
revoke all on sequence public.booking_code_seq from public, anon, authenticated;

create or replace function public.prepare_booking_insert()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if auth.uid() is not null and not public.is_admin() then
    new.booking_code := 'CTA-' || nextval('public.booking_code_seq');
    new.driver_id := null;
    new.status := 'Pending';
    new.created_at := now();
    new.updated_at := now();
  elsif new.booking_code is null or length(trim(new.booking_code)) = 0 then
    new.booking_code := 'CTA-' || nextval('public.booking_code_seq');
  end if;
  return new;
end;
$$;

revoke all on function public.prepare_booking_insert() from public, anon, authenticated;

drop trigger if exists trg_prepare_booking_insert on public.bookings;
create trigger trg_prepare_booking_insert
before insert on public.bookings
for each row
execute function public.prepare_booking_insert();

-- 4) Enforce strict booking state machine, field immutability, safe reject & single-driver lock
create or replace function public.guard_booking_updates()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_driver_id uuid;
begin
  new.updated_at := now();

  -- Direct SQL migrations or active admins can administer booking state safely.
  if auth.uid() is null or public.is_admin() then
    return new;
  end if;

  -- Core booking attributes are immutable for customers and drivers.
  if new.id is distinct from old.id
     or new.booking_code is distinct from old.booking_code
     or new.customer_id is distinct from old.customer_id
     or new.service_id is distinct from old.service_id
     or new.service is distinct from old.service
     or new.pickup_location is distinct from old.pickup_location
     or new.drop_location is distinct from old.drop_location
     or new.vehicle_type is distinct from old.vehicle_type
     or new.car_model is distinct from old.car_model
     or new.estimated_distance is distinct from old.estimated_distance
     or new.created_at is distinct from old.created_at then
    raise exception 'Core booking details cannot be altered after creation.';
  end if;

  -- Customer transitions: only active customers, Pending -> Cancelled (no driver assigned).
  if auth.uid() = old.customer_id then
    if not public.is_active_customer() then
      raise exception 'Suspended accounts cannot modify bookings.';
    end if;
    if old.status = 'Pending' and old.driver_id is null and new.status = 'Cancelled' and new.driver_id is null then
      return new;
    end if;
    raise exception 'Customers can only cancel Pending bookings.';
  end if;

  -- Driver transitions: must be an approved, active driver.
  v_driver_id := public.current_driver_id();
  if v_driver_id is null then
    raise exception 'Only approved active drivers can update bookings.';
  end if;

  if old.status = 'Pending' then
    if not public.is_online_approved_driver() then
      raise exception 'Driver must be approved, active, and online to accept Pending bookings.';
    end if;
    if old.driver_id is not null then
      raise exception 'Booking has already been claimed by another driver.';
    end if;
    -- Driver rejection must NOT set bookings.status = 'Rejected'; use reject_booking() instead.
    if new.status = 'Accepted' and new.driver_id = v_driver_id then
      if exists (
        select 1
        from public.booking_driver_rejections r
        where r.booking_id = old.id
          and r.driver_id = v_driver_id
      ) then
        raise exception 'You have already rejected this booking.';
      end if;
      return new;
    end if;
    raise exception 'Pending bookings can only transition to Accepted by an eligible driver. Record rejections in booking_driver_rejections.';
  end if;

  -- Subsequent transitions only by the already-assigned approved driver.
  if old.driver_id is distinct from v_driver_id or new.driver_id is distinct from old.driver_id then
    raise exception 'Only the assigned driver can update this booking.';
  end if;

  if old.status = 'Accepted' and new.status in ('In Progress', 'Completed') then
    return new;
  end if;

  if old.status = 'In Progress' and new.status = 'Completed' then
    return new;
  end if;

  raise exception 'Invalid booking status transition from % to %.', old.status, new.status;
end;
$$;

revoke all on function public.guard_booking_updates() from public, anon, authenticated;

drop trigger if exists trg_guard_booking_updates on public.bookings;
create trigger trg_guard_booking_updates
before update on public.bookings
for each row
execute function public.guard_booking_updates();

-- 5) Automatic immutable booking status history logger
create or replace function public.log_booking_status_change()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_role text;
begin
  if tg_op = 'INSERT' then
    select role into v_role from public.profiles where id = auth.uid();
    insert into public.booking_status_history (
      booking_id, previous_status, new_status, changed_by, changed_by_role, note
    ) values (
      new.id, null, new.status, coalesce(auth.uid(), new.customer_id), coalesce(v_role, 'customer'), 'Booking created'
    );
    return new;
  end if;

  if tg_op = 'UPDATE' and new.status is distinct from old.status then
    select role into v_role from public.profiles where id = auth.uid();
    insert into public.booking_status_history (
      booking_id, previous_status, new_status, changed_by, changed_by_role, note
    ) values (
      new.id,
      old.status,
      new.status,
      auth.uid(),
      coalesce(v_role, 'system'),
      'Status changed from ' || old.status || ' to ' || new.status
    );
  end if;

  return new;
end;
$$;

revoke all on function public.log_booking_status_change() from public, anon, authenticated;

drop trigger if exists trg_log_booking_status_change on public.bookings;
create trigger trg_log_booking_status_change
after insert or update of status on public.bookings
for each row
execute function public.log_booking_status_change();

-- 6) Guard per-driver rejection inserts (only unclaimed Pending bookings by eligible driver)
create or replace function public.guard_booking_rejection_insert()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_driver_id uuid;
  v_booking_status text;
  v_assigned_driver_id uuid;
begin
  if auth.uid() is not null and not public.is_admin() then
    v_driver_id := public.current_driver_id();
    if v_driver_id is null or new.driver_id is distinct from v_driver_id then
      raise exception 'Only approved active drivers can reject bookings for themselves.';
    end if;
    if not public.is_online_approved_driver() then
      raise exception 'Driver must be online to reject Pending bookings.';
    end if;
  end if;

  select status, driver_id
  into v_booking_status, v_assigned_driver_id
  from public.bookings
  where id = new.booking_id
  for share;

  if not found then
    raise exception 'Booking not found.';
  end if;

  if v_booking_status <> 'Pending' or v_assigned_driver_id is not null then
    raise exception 'Only unclaimed Pending bookings can be rejected.';
  end if;

  new.rejection_reason := nullif(trim(coalesce(new.rejection_reason, '')), '');
  new.rejected_at := now();
  return new;
end;
$$;

revoke all on function public.guard_booking_rejection_insert() from public, anon, authenticated;

drop trigger if exists trg_guard_booking_rejection on public.booking_driver_rejections;
create trigger trg_guard_booking_rejection
before insert on public.booking_driver_rejections
for each row
execute function public.guard_booking_rejection_insert();

-- ============================================================================
-- ATOMIC RPCs FOR DRIVER BOOKING ACCEPTANCE & REJECTION
-- ============================================================================
create or replace function public.accept_booking(p_booking_id uuid)
returns public.bookings
language plpgsql
security invoker
set search_path = public, pg_temp
as $$
declare
  v_driver_id uuid;
  v_booking public.bookings;
  v_already_rejected boolean;
  v_updated public.bookings;
begin
  v_driver_id := public.current_driver_id();
  if v_driver_id is null then
    raise exception 'Only approved active drivers can accept bookings.';
  end if;
  if not public.is_online_approved_driver() then
    raise exception 'Driver must be online to accept Pending bookings.';
  end if;

  -- Step 1: Lock target booking row FOR UPDATE before checking rejection state.
  select *
  into v_booking
  from public.bookings
  where id = p_booking_id
  for update;

  -- Step 2: Check current driver's rejection record in a separate SQL command
  -- so it sees commits finalized while waiting for the row lock.
  select exists (
    select 1
    from public.booking_driver_rejections r
    where r.booking_id = p_booking_id
      and r.driver_id = v_driver_id
  )
  into v_already_rejected;

  if v_already_rejected then
    raise exception 'Booking cannot be accepted because it was previously rejected by you.';
  end if;

  if v_booking.id is null or v_booking.status <> 'Pending' or v_booking.driver_id is not null then
    raise exception 'Booking is no longer Pending or was already accepted by another driver.';
  end if;

  -- Step 3: Transition locked booking to Accepted.
  update public.bookings
  set status = 'Accepted',
      driver_id = v_driver_id
  where id = p_booking_id
    and status = 'Pending'
    and driver_id is null
  returning * into v_updated;

  if v_updated.id is null then
    raise exception 'Booking is no longer Pending or was already accepted by another driver.';
  end if;

  return v_updated;
end;
$$;

revoke all on function public.accept_booking(uuid) from public, anon;
grant execute on function public.accept_booking(uuid) to authenticated;

drop function if exists public.reject_booking(uuid);
drop function if exists public.reject_booking(uuid, text);

create or replace function public.reject_booking(p_booking_id uuid, p_reason text default null)
returns public.booking_driver_rejections
language plpgsql
security invoker
set search_path = public, pg_temp
as $$
declare
  v_driver_id uuid;
  v_rejection public.booking_driver_rejections;
begin
  v_driver_id := public.current_driver_id();
  if v_driver_id is null then
    raise exception 'Only approved active drivers can reject bookings.';
  end if;
  if not public.is_online_approved_driver() then
    raise exception 'Driver must be online to reject Pending bookings.';
  end if;

  insert into public.booking_driver_rejections (booking_id, driver_id, rejection_reason)
  values (p_booking_id, v_driver_id, p_reason)
  returning * into v_rejection;

  return v_rejection;
end;
$$;

revoke all on function public.reject_booking(uuid, text) from public, anon;
grant execute on function public.reject_booking(uuid, text) to authenticated;

-- ============================================================================
-- TABLE GRANTS (Explicit Least-Privilege Complement to RLS)
-- ============================================================================
revoke all on table
  public.profiles,
  public.drivers,
  public.services,
  public.bookings,
  public.booking_status_history,
  public.booking_driver_rejections
from public, anon, authenticated;

grant select on table public.services to anon;
grant select, insert, update on table public.profiles to authenticated;
grant select, insert, update on table public.drivers to authenticated;
grant select, insert, update, delete on table public.services to authenticated;
grant select, insert, update on table public.bookings to authenticated;
grant select on table public.booking_status_history to authenticated;
grant select, insert on table public.booking_driver_rejections to authenticated;

-- ============================================================================
-- ROW LEVEL SECURITY (RLS) POLICIES (Non-Recursive)
-- ============================================================================
alter table public.profiles enable row level security;
alter table public.drivers enable row level security;
alter table public.services enable row level security;
alter table public.bookings enable row level security;
alter table public.booking_status_history enable row level security;
alter table public.booking_driver_rejections enable row level security;

-- PROFILES POLICIES
drop policy if exists "profiles_select_own_or_admin" on public.profiles;
create policy "profiles_select_own_or_admin"
on public.profiles for select
to authenticated
using (auth.uid() = id or public.is_admin());

drop policy if exists "profiles_insert_self" on public.profiles;
create policy "profiles_insert_self"
on public.profiles for insert
to authenticated
with check (
  auth.uid() = id
  and role in ('customer', 'driver')
  and account_status = 'active'
);

drop policy if exists "profiles_update_self" on public.profiles;
create policy "profiles_update_self"
on public.profiles for update
to authenticated
using (auth.uid() = id and account_status = 'active')
with check (auth.uid() = id and account_status = 'active');

drop policy if exists "profiles_admin_update_all" on public.profiles;
create policy "profiles_admin_update_all"
on public.profiles for update
to authenticated
using (public.is_admin())
with check (public.is_admin());

-- DRIVERS POLICIES
drop policy if exists "drivers_select_policy" on public.drivers;
create policy "drivers_select_policy"
on public.drivers for select
to authenticated
using (
  auth.uid() = user_id
  or public.is_admin()
  or (
    verification_status = 'approved'
    and exists (
      select 1 from public.bookings b
      where b.driver_id = drivers.id
        and b.customer_id = auth.uid()
    )
  )
);

drop policy if exists "drivers_insert_self" on public.drivers;
create policy "drivers_insert_self"
on public.drivers for insert
to authenticated
with check (
  auth.uid() = user_id
  and verification_status = 'pending'
  and availability_status = 'offline'
);

drop policy if exists "drivers_update_self" on public.drivers;
create policy "drivers_update_self"
on public.drivers for update
to authenticated
using (auth.uid() = user_id)
with check (auth.uid() = user_id);

drop policy if exists "drivers_admin_update_all" on public.drivers;
create policy "drivers_admin_update_all"
on public.drivers for update
to authenticated
using (public.is_admin())
with check (public.is_admin());

-- SERVICES POLICIES
drop policy if exists "services_public_read_active" on public.services;
drop policy if exists "services_anon_read_active" on public.services;
create policy "services_anon_read_active"
on public.services for select
to anon
using (is_active = true);

drop policy if exists "services_auth_read" on public.services;
create policy "services_auth_read"
on public.services for select
to authenticated
using (is_active = true or public.is_admin());

drop policy if exists "services_admin_manage" on public.services;
drop policy if exists "services_admin_insert" on public.services;
create policy "services_admin_insert"
on public.services for insert
to authenticated
with check (public.is_admin());

drop policy if exists "services_admin_update" on public.services;
create policy "services_admin_update"
on public.services for update
to authenticated
using (public.is_admin())
with check (public.is_admin());

drop policy if exists "services_admin_delete" on public.services;
create policy "services_admin_delete"
on public.services for delete
to authenticated
using (public.is_admin());

-- BOOKINGS POLICIES
drop policy if exists "bookings_select_policy" on public.bookings;
create policy "bookings_select_policy"
on public.bookings for select
to authenticated
using (
  customer_id = auth.uid()
  or public.is_admin()
  or (
    public.current_driver_id() is not null
    and (
      driver_id = public.current_driver_id()
      or (
        status = 'Pending'
        and driver_id is null
        and public.is_online_approved_driver()
        and not exists (
          select 1
          from public.booking_driver_rejections r
          where r.booking_id = bookings.id
            and r.driver_id = public.current_driver_id()
        )
      )
    )
  )
);

drop policy if exists "bookings_customer_insert" on public.bookings;
create policy "bookings_customer_insert"
on public.bookings for insert
to authenticated
with check (
  public.is_active_customer()
  and customer_id = auth.uid()
  and driver_id is null
  and status = 'Pending'
);

drop policy if exists "bookings_customer_cancel_pending" on public.bookings;
create policy "bookings_customer_cancel_pending"
on public.bookings for update
to authenticated
using (public.is_active_customer() and customer_id = auth.uid() and status = 'Pending' and driver_id is null)
with check (public.is_active_customer() and customer_id = auth.uid() and status = 'Cancelled' and driver_id is null);

drop policy if exists "bookings_driver_update" on public.bookings;
create policy "bookings_driver_update"
on public.bookings for update
to authenticated
using (
  public.current_driver_id() is not null
  and (
    (
      status = 'Pending'
      and driver_id is null
      and public.is_online_approved_driver()
      and not exists (
        select 1
        from public.booking_driver_rejections r
        where r.booking_id = bookings.id
          and r.driver_id = public.current_driver_id()
      )
    )
    or (
      driver_id = public.current_driver_id()
      and status in ('Accepted', 'In Progress')
    )
  )
)
with check (
  public.current_driver_id() is not null
  and driver_id = public.current_driver_id()
  and status in ('Accepted', 'In Progress', 'Completed')
);

drop policy if exists "bookings_admin_manage" on public.bookings;
drop policy if exists "bookings_admin_update" on public.bookings;
create policy "bookings_admin_update"
on public.bookings for update
to authenticated
using (public.is_admin())
with check (public.is_admin());

-- BOOKING DRIVER REJECTIONS POLICIES (Private to rejecting driver & Admin)
drop policy if exists "bdr_select_own_or_admin" on public.booking_driver_rejections;
create policy "bdr_select_own_or_admin"
on public.booking_driver_rejections for select
to authenticated
using (
  driver_id = public.current_driver_id()
  or public.is_admin()
);

drop policy if exists "bdr_driver_insert" on public.booking_driver_rejections;
create policy "bdr_driver_insert"
on public.booking_driver_rejections for insert
to authenticated
with check (
  public.current_driver_id() is not null
  and driver_id = public.current_driver_id()
);

-- BOOKING STATUS HISTORY POLICIES (Read-only to authorized participants & Admin)
drop policy if exists "booking_history_select_policy" on public.booking_status_history;
create policy "booking_history_select_policy"
on public.booking_status_history for select
to authenticated
using (
  public.is_admin()
  or exists (
    select 1
    from public.bookings b
    where b.id = booking_status_history.booking_id
      and (
        b.customer_id = auth.uid()
        or b.driver_id = public.current_driver_id()
      )
  )
);
