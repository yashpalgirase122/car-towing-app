-- ============================================================================
-- CAR TOWING APP - Hardened Supabase Verification & Concurrency Test Suite
-- ============================================================================
-- IMPORTANT:
-- - This file has NOT been executed locally (psql is not installed here).
-- - Run Part 1 in a LIVE Supabase SQL Editor after running schema.sql & seed.sql.
-- - Part 1 runs inside `BEGIN; ... ROLLBACK;` with zero false-positive catches.
-- - Part 2 uses committed disposable fixtures for two-session concurrency tests
--   plus an idempotent setup (Step A) and strictly scoped Cleanup (Step F).
-- ============================================================================

-- ############################################################################
-- PART 1: SINGLE-SESSION TRANSACTIONAL SECURITY, SEED & STATE-MACHINE TESTS
-- ############################################################################
begin;

-- ----------------------------------------------------------------------------
-- PRE-CHECK: Seed Schema Constraint, Expected Services & Idempotency Tests
-- ----------------------------------------------------------------------------
-- Clearly separates:
--   (1) Schema UNIQUE constraint + all 5 expected seed service names
--   (2) Single-row UPSERT idempotency check
--   (3) Full 5-row `seed.sql` re-run idempotency check (no invented prices)
do $$
declare
  v_unique_exists boolean;
  v_expected_names text[] := array[
    'Car Towing',
    'Accident Recovery',
    'Breakdown Assistance',
    'Battery Jump Start',
    'Flat Tyre Assistance'
  ];
  v_matched_names int;
  v_before_count int;
  v_after_single_count int;
  v_after_full_count int;
begin
  -- 1. Verify UNIQUE constraint on public.services(service_name)
  select exists (
    select 1
    from pg_constraint c
    join pg_class t on t.oid = c.conrelid
    join pg_namespace n on n.oid = t.relnamespace
    join pg_attribute a on a.attrelid = t.oid and a.attnum = any (c.conkey)
    where n.nspname = 'public'
      and t.relname = 'services'
      and c.contype = 'u'
      and a.attname = 'service_name'
  ) into v_unique_exists;

  if not v_unique_exists then
    raise exception 'TEST FAIL: public.services.service_name is missing a UNIQUE constraint';
  end if;

  -- 2. Verify all 5 expected services from seed.sql exist with unique names
  select count(*) into v_before_count from public.services;
  if v_before_count < 5 then
    raise exception 'TEST FAIL: expected at least 5 seeded services before re-run check, got %', v_before_count;
  end if;

  select count(distinct service_name)
  into v_matched_names
  from public.services
  where service_name = any (v_expected_names);

  if v_matched_names <> 5 then
    raise exception 'TEST FAIL: expected all 5 unique seed services, found %', v_matched_names;
  end if;

  -- 3. Single-row UPSERT test (isolated single service must not create duplicates)
  insert into public.services (service_name, description, eta_label, is_active)
  values ('Car Towing', 'Safe flatbed and wheel-lift towing for sedans, SUVs, and luxury cars.', '15-20 min', true)
  on conflict (service_name) do update
  set description = excluded.description,
      eta_label = excluded.eta_label,
      is_active = excluded.is_active;

  select count(*) into v_after_single_count from public.services;
  if v_after_single_count <> v_before_count then
    raise exception 'TEST FAIL: single-row UPSERT changed service count from % to %', v_before_count, v_after_single_count;
  end if;

  -- 4. Full seed.sql re-run test (complete 5-row statement matching supabase/seed.sql)
  insert into public.services (service_name, description, eta_label, is_active)
  values
    ('Car Towing', 'Safe flatbed and wheel-lift towing for sedans, SUVs, and luxury cars.', '15-20 min', true),
    ('Accident Recovery', 'Specialized heavy-winch extraction and collision scene vehicle transport.', 'Priority', true),
    ('Breakdown Assistance', 'On-spot roadside diagnostics, mechanical fixes, or tow to your nearest workshop.', '20-25 min', true),
    ('Battery Jump Start', 'Surge-protected jump start service for dead batteries at home or roadside.', '15 min', true),
    ('Flat Tyre Assistance', 'Quick spare tyre swap, lug-nut removal, or mobile puncture inflation.', '15-20 min', true)
  on conflict (service_name) do update
  set
    description = excluded.description,
    eta_label = excluded.eta_label,
    is_active = excluded.is_active;

  select count(*) into v_after_full_count from public.services;
  if v_after_full_count <> v_before_count then
    raise exception 'TEST FAIL: full seed.sql re-run changed service count from % to %', v_before_count, v_after_full_count;
  end if;

  select count(*)
  into v_matched_names
  from public.services
  where (service_name = 'Car Towing' and eta_label = '15-20 min' and is_active = true)
     or (service_name = 'Accident Recovery' and eta_label = 'Priority' and is_active = true)
     or (service_name = 'Breakdown Assistance' and eta_label = '20-25 min' and is_active = true)
     or (service_name = 'Battery Jump Start' and eta_label = '15 min' and is_active = true)
     or (service_name = 'Flat Tyre Assistance' and eta_label = '15-20 min' and is_active = true);

  if v_matched_names <> 5 then
    raise exception 'TEST FAIL: full seed.sql re-run corrupted expected service attributes (matched=%)', v_matched_names;
  end if;
end $$;

-- Insert an inactive service strictly to verify anon & non-admin RLS hides inactive rows
insert into public.services (service_name, description, eta_label, is_active)
values ('__Test Inactive Service__', 'Should be hidden from anon and non-admin roles', 'N/A', false)
on conflict (service_name) do nothing;

-- Setup disposable test users inside this rolled-back transaction
insert into auth.users (id, email, raw_user_meta_data, aud, role)
values
  ('11111111-1111-1111-1111-111111111111', 'cust1@test.local',    '{"full_name":"Cust One","phone":"9000000001","role":"admin"}'::jsonb,    'authenticated', 'authenticated'),
  ('66666666-6666-6666-6666-666666666666', 'cust2@test.local',    '{"full_name":"Cust Two","phone":"9000000006","role":"customer"}'::jsonb, 'authenticated', 'authenticated'),
  ('22222222-2222-2222-2222-222222222222', 'drv1@test.local',     '{"full_name":"Driver One","phone":"9000000002","role":"driver"}'::jsonb, 'authenticated', 'authenticated'),
  ('33333333-3333-3333-3333-333333333333', 'drv2@test.local',     '{"full_name":"Driver Two","phone":"9000000003","role":"driver"}'::jsonb, 'authenticated', 'authenticated'),
  ('55555555-5555-5555-5555-555555555555', 'drv3@test.local',     '{"full_name":"Driver Three","phone":"9000000005","role":"driver"}'::jsonb,'authenticated', 'authenticated'),
  ('77777777-7777-7777-7777-777777777777', 'drv_unapp@test.local', '{"full_name":"Unapproved Drv","phone":"9000000007","role":"driver"}'::jsonb,'authenticated', 'authenticated'),
  ('44444444-4444-4444-4444-444444444444', 'admin1@test.local',   '{"full_name":"Admin One","phone":"9000000004","role":"customer"}'::jsonb,'authenticated', 'authenticated')
on conflict (id) do nothing;

-- Promote only admin1 directly as SQL Editor (auth.uid() is null)
update public.profiles
set role = 'admin',
    account_status = 'active'
where id = '44444444-4444-4444-4444-444444444444';

-- TEST 1: handle_new_user() stripped spoofed 'admin' metadata down to 'customer'
do $$
declare
  v_role text;
begin
  select role into v_role from public.profiles where id = '11111111-1111-1111-1111-111111111111';
  if v_role is distinct from 'customer' then
    raise exception 'TEST FAIL: handle_new_user allowed unsafe role %', v_role;
  end if;
end $$;

-- ----------------------------------------------------------------------------
-- TEST 2: Anonymous (`anon`) Access — Auth Context, Grants vs RLS Zero-Row Checks
-- ----------------------------------------------------------------------------
set local role anon;
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claim.role', 'anon', true);
select set_config('request.jwt.claims', '{}', true);

do $$
declare
  v_active_count int;
  v_inactive_count int;
  v_blocked boolean;
begin
  if auth.uid() is not null or auth.role() is distinct from 'anon' then
    raise exception 'TEST FAIL: expected anon context (uid=null, role=anon), got uid=%, role=%', auth.uid(), auth.role();
  end if;

  -- 2a. anon CAN read active services; inactive service returns 0 rows via RLS (NOT permission error)
  select count(*) into v_active_count from public.services where is_active = true;
  if v_active_count < 5 then
    raise exception 'TEST FAIL: anon could not read seeded active services (count=%)', v_active_count;
  end if;

  select count(*) into v_inactive_count from public.services where service_name = '__Test Inactive Service__';
  if v_inactive_count <> 0 then
    raise exception 'TEST FAIL: anon saw % inactive service rows', v_inactive_count;
  end if;

  -- 2b. anon is DENIED table privilege (42501 insufficient_privilege) on private tables
  v_blocked := false;
  begin
    perform count(*) from public.profiles;
  exception when insufficient_privilege then
    if sqlstate = '42501' and sqlerrm like 'permission denied for %' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then
    raise exception 'TEST FAIL: anon was not denied SELECT on public.profiles';
  end if;

  v_blocked := false;
  begin
    perform count(*) from public.bookings;
  exception when insufficient_privilege then
    if sqlstate = '42501' and sqlerrm like 'permission denied for %' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then
    raise exception 'TEST FAIL: anon was not denied SELECT on public.bookings';
  end if;

  v_blocked := false;
  begin
    perform count(*) from public.booking_driver_rejections;
  exception when insufficient_privilege then
    if sqlstate = '42501' and sqlerrm like 'permission denied for %' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then
    raise exception 'TEST FAIL: anon was not denied SELECT on public.booking_driver_rejections';
  end if;

  -- 2c. anon CANNOT insert into services, call RPCs, or call booking_code_seq
  v_blocked := false;
  begin
    insert into public.services (service_name, description) values ('Anon Hack', 'Invalid');
  exception when insufficient_privilege then
    if sqlstate = '42501' and sqlerrm like 'permission denied for %' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then
    raise exception 'TEST FAIL: anon inserted into public.services';
  end if;

  v_blocked := false;
  begin
    perform public.accept_booking(gen_random_uuid());
  exception when insufficient_privilege then
    if sqlstate = '42501' and sqlerrm like 'permission denied for %' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then
    raise exception 'TEST FAIL: anon executed accept_booking(uuid)';
  end if;

  v_blocked := false;
  begin
    perform public.reject_booking(gen_random_uuid(), 'anon');
  exception when insufficient_privilege then
    if sqlstate = '42501' and sqlerrm like 'permission denied for %' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then
    raise exception 'TEST FAIL: anon executed reject_booking(uuid, text)';
  end if;

  v_blocked := false;
  begin
    perform nextval('public.booking_code_seq');
  exception when insufficient_privilege then
    if sqlstate = '42501' and sqlerrm like 'permission denied for %' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then
    raise exception 'TEST FAIL: anon accessed booking_code_seq';
  end if;
end $$;

reset role;
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claim.role', '', true);
select set_config('request.jwt.claims', '', true);

-- ----------------------------------------------------------------------------
-- TEST 3: Customer Security, Sequence Lock, Bookings, History & Privacy Isolation
-- ----------------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', true);
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

do $$
declare
  v_blocked boolean;
  v_booking_cancel_id uuid;
  v_booking_accept_id uuid;
  v_booking_reject_id uuid;
  v_hist_count int;
  v_other_profiles int;
  v_rej_rows int;
  v_inactive_cust int;
  v_rows int;
begin
  if auth.uid() is distinct from '11111111-1111-1111-1111-111111111111'::uuid
     or auth.role() is distinct from 'authenticated' then
    raise exception 'TEST FAIL: Customer 1 auth context mismatch (uid=%, role=%)', auth.uid(), auth.role();
  end if;

  -- Inactive services remain hidden from non-admin authenticated users
  select count(*) into v_inactive_cust from public.services where service_name = '__Test Inactive Service__';
  if v_inactive_cust <> 0 then
    raise exception 'TEST FAIL: authenticated customer saw % inactive service rows', v_inactive_cust;
  end if;

  -- 3a. Customer CANNOT escalate role or change account_status
  v_blocked := false;
  begin
    update public.profiles set role = 'admin' where id = auth.uid();
  exception when raise_exception then
    if sqlstate = 'P0001' and sqlerrm = 'You are not allowed to change your account role.' then
      v_blocked := true;
    else
      raise;
    end if;
  end;
  if not v_blocked then
    raise exception 'TEST FAIL: customer escalated own role to admin';
  end if;

  v_blocked := false;
  begin
    update public.profiles set account_status = 'suspended' where id = auth.uid();
  exception when raise_exception then
    if sqlstate = 'P0001' and sqlerrm = 'You are not allowed to change your account status.' then
      v_blocked := true;
    else
      raise;
    end if;
  end;
  if not v_blocked then
    raise exception 'TEST FAIL: customer changed own account_status';
  end if;

  -- 3b. Customer CANNOT view another user's profile (0 rows via RLS, NOT 42501)
  select count(*) into v_other_profiles
  from public.profiles
  where id = '66666666-6666-6666-6666-666666666666';
  if v_other_profiles <> 0 then
    raise exception 'TEST FAIL: customer read another customer profile (% rows)', v_other_profiles;
  end if;

  -- 3c. Customer CANNOT access booking_code_seq directly (42501), MUST succeed inserting booking
  v_blocked := false;
  begin
    perform nextval('public.booking_code_seq');
  exception when insufficient_privilege then
    if sqlstate = '42501' and sqlerrm like 'permission denied for %' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then
    raise exception 'TEST FAIL: authenticated customer directly accessed booking_code_seq';
  end if;

  insert into public.bookings (customer_id, service, pickup_location, drop_location, vehicle_type, car_model)
  values (auth.uid(), 'Car Towing', 'Cancel Point', 'Garage', 'Sedan', 'Honda City')
  returning id into v_booking_cancel_id;

  -- 3d. Customer CANNOT tamper with immutable columns (pickup_location, drop_location) or invalid transition
  v_blocked := false;
  begin
    update public.bookings set pickup_location = 'Tampered' where id = v_booking_cancel_id;
  exception when raise_exception then
    if sqlstate = 'P0001' and sqlerrm = 'Core booking details cannot be altered after creation.' then
      v_blocked := true;
    else
      raise;
    end if;
  end;
  if not v_blocked then
    raise exception 'TEST FAIL: customer altered immutable pickup_location';
  end if;

  v_blocked := false;
  begin
    update public.bookings set drop_location = 'Tampered Drop' where id = v_booking_cancel_id;
  exception when raise_exception then
    if sqlstate = 'P0001' and sqlerrm = 'Core booking details cannot be altered after creation.' then
      v_blocked := true;
    else
      raise;
    end if;
  end;
  if not v_blocked then
    raise exception 'TEST FAIL: customer altered immutable drop_location';
  end if;

  v_blocked := false;
  begin
    update public.bookings set status = 'Accepted' where id = v_booking_cancel_id;
  exception when raise_exception then
    if sqlstate = 'P0001' and sqlerrm = 'Customers can only cancel Pending bookings.' then
      v_blocked := true;
    else
      raise;
    end if;
  end;
  if not v_blocked then
    raise exception 'TEST FAIL: customer set own booking status to Accepted';
  end if;

  -- 3e. Customer CAN cancel Pending booking -> booking_status_history records both events;
  --     re-updating an already-Cancelled booking hits RLS USING -> ROW_COUNT = 0.
  update public.bookings set status = 'Cancelled' where id = v_booking_cancel_id;
  select count(*) into v_hist_count from public.booking_status_history where booking_id = v_booking_cancel_id;
  if v_hist_count <> 2 then
    raise exception 'TEST FAIL: expected 2 status history rows, got %', v_hist_count;
  end if;

  update public.bookings set status = 'Cancelled' where id = v_booking_cancel_id;
  get diagnostics v_rows = row_count;
  if v_rows <> 0 then
    raise exception 'TEST FAIL: expected 0 rows updating non-Pending booking as customer, got %', v_rows;
  end if;

  -- 3f. Direct INSERT/UPDATE/DELETE to booking_status_history & DELETE on bookings/rejections must raise 42501
  v_blocked := false;
  begin
    insert into public.booking_status_history (booking_id, new_status) values (v_booking_cancel_id, 'Completed');
  exception when insufficient_privilege then
    if sqlstate = '42501' and sqlerrm like 'permission denied for %' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then
    raise exception 'TEST FAIL: customer wrote directly to booking_status_history';
  end if;

  v_blocked := false;
  begin
    update public.booking_status_history set note = 'Tampered' where booking_id = v_booking_cancel_id;
  exception when insufficient_privilege then
    if sqlstate = '42501' and sqlerrm like 'permission denied for %' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then
    raise exception 'TEST FAIL: customer updated booking_status_history';
  end if;

  v_blocked := false;
  begin
    delete from public.booking_status_history where booking_id = v_booking_cancel_id;
  exception when insufficient_privilege then
    if sqlstate = '42501' and sqlerrm like 'permission denied for %' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then
    raise exception 'TEST FAIL: customer deleted from booking_status_history';
  end if;

  v_blocked := false;
  begin
    delete from public.bookings where id = v_booking_cancel_id;
  exception when insufficient_privilege then
    if sqlstate = '42501' and sqlerrm like 'permission denied for %' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then
    raise exception 'TEST FAIL: customer deleted a booking';
  end if;

  v_blocked := false;
  begin
    delete from public.booking_driver_rejections;
  exception when insufficient_privilege then
    if sqlstate = '42501' and sqlerrm like 'permission denied for %' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then
    raise exception 'TEST FAIL: customer had DELETE privilege on booking_driver_rejections';
  end if;

  -- 3g. Customer SELECT on booking_driver_rejections returns 0 rows (RLS privacy)
  select count(*) into v_rej_rows from public.booking_driver_rejections;
  if v_rej_rows <> 0 then
    raise exception 'TEST FAIL: customer read private rejection rows (%)', v_rej_rows;
  end if;

  -- Create two Pending bookings for driver online/offline and multi-driver rejection tests
  insert into public.bookings (customer_id, service, pickup_location, drop_location, vehicle_type, car_model)
  values (auth.uid(), 'Car Towing', 'Highway 4', 'Central Garage', 'SUV', 'Toyota Fortuner')
  returning id into v_booking_accept_id;

  insert into public.bookings (customer_id, service, pickup_location, drop_location, vehicle_type, car_model)
  values (auth.uid(), 'Battery Jump Start', 'Elm St', 'Home', 'Hatchback', 'VW Golf')
  returning id into v_booking_reject_id;

  perform set_config('app.b_cancel', v_booking_cancel_id::text, true);
  perform set_config('app.b_accept', v_booking_accept_id::text, true);
  perform set_config('app.b_reject', v_booking_reject_id::text, true);
end $$;

reset role;
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claim.role', '', true);
select set_config('request.jwt.claims', '', true);

-- 3h. Customer 2 privacy check: CANNOT see or cancel Customer 1's bookings or view Customer 1's history
set local role authenticated;
select set_config('request.jwt.claim.sub', '66666666-6666-6666-6666-666666666666', true);
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claims', '{"sub":"66666666-6666-6666-6666-666666666666","role":"authenticated"}', true);

do $$
declare
  v_seen_bookings int;
  v_seen_history int;
  v_rows int;
begin
  if auth.uid() is distinct from '66666666-6666-6666-6666-666666666666'::uuid then
    raise exception 'TEST FAIL: Customer 2 auth context mismatch (%)', auth.uid();
  end if;

  select count(*) into v_seen_bookings
  from public.bookings
  where customer_id = '11111111-1111-1111-1111-111111111111';
  if v_seen_bookings <> 0 then
    raise exception 'TEST FAIL: Customer 2 saw % of Customer 1 bookings', v_seen_bookings;
  end if;

  select count(*) into v_seen_history
  from public.booking_status_history
  where booking_id in (
    current_setting('app.b_cancel')::uuid,
    current_setting('app.b_accept')::uuid,
    current_setting('app.b_reject')::uuid
  );
  if v_seen_history <> 0 then
    raise exception 'TEST FAIL: Customer 2 read % status history rows of Customer 1', v_seen_history;
  end if;

  update public.bookings
  set status = 'Cancelled'
  where id = current_setting('app.b_accept')::uuid;
  get diagnostics v_rows = row_count;
  if v_rows <> 0 then
    raise exception 'TEST FAIL: Customer 2 modified Customer 1 booking (% rows)', v_rows;
  end if;
end $$;

reset role;
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claim.role', '', true);
select set_config('request.jwt.claims', '', true);

-- ----------------------------------------------------------------------------
-- TEST 4: Register Drivers (1, 2, 3, Unapproved), Cross-User Locks & Unapproved Locks
-- ----------------------------------------------------------------------------
-- Driver 1
set local role authenticated;
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', true);
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);
insert into public.drivers (user_id, city, vehicle_type, vehicle_number, vehicle_capacity)
values (auth.uid(), 'Austin', 'Flatbed', 'TX-01-9999', '2.5 Tons');
reset role;
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claim.role', '', true);
select set_config('request.jwt.claims', '', true);

-- Driver 2
set local role authenticated;
select set_config('request.jwt.claim.sub', '33333333-3333-3333-3333-333333333333', true);
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claims', '{"sub":"33333333-3333-3333-3333-333333333333","role":"authenticated"}', true);
insert into public.drivers (user_id, city, vehicle_type, vehicle_number, vehicle_capacity)
values (auth.uid(), 'Austin', 'Wheel-Lift', 'TX-02-8888', '2 Tons');
reset role;
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claim.role', '', true);
select set_config('request.jwt.claims', '', true);

-- Driver 3
set local role authenticated;
select set_config('request.jwt.claim.sub', '55555555-5555-5555-5555-555555555555', true);
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claims', '{"sub":"55555555-5555-5555-5555-555555555555","role":"authenticated"}', true);
insert into public.drivers (user_id, city, vehicle_type, vehicle_number, vehicle_capacity)
values (auth.uid(), 'Austin', 'Flatbed', 'TX-03-7777', '3 Tons');
reset role;
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claim.role', '', true);
select set_config('request.jwt.claims', '', true);

-- Unapproved Driver + self-approval, cross-driver approval, online & RPC blocks
set local role authenticated;
select set_config('request.jwt.claim.sub', '77777777-7777-7777-7777-777777777777', true);
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claims', '{"sub":"77777777-7777-7777-7777-777777777777","role":"authenticated"}', true);
insert into public.drivers (user_id, city, vehicle_type, vehicle_number, vehicle_capacity)
values (auth.uid(), 'Austin', 'Flatbed', 'TX-00-0000', '2 Tons');

do $$
declare
  v_blocked boolean;
  v_rows int;
begin
  v_blocked := false;
  begin
    update public.drivers set verification_status = 'approved' where user_id = auth.uid();
  exception when raise_exception then
    if sqlstate = 'P0001' and sqlerrm = 'Drivers cannot approve or reject their own verification status.' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then raise exception 'TEST FAIL: unapproved driver self-approved'; end if;

  -- Non-admin cannot approve another driver either (RLS USING filters to 0 rows)
  update public.drivers
  set verification_status = 'approved'
  where user_id = '22222222-2222-2222-2222-222222222222';
  get diagnostics v_rows = row_count;
  if v_rows <> 0 then
    raise exception 'TEST FAIL: non-admin driver updated another driver row (% rows)', v_rows;
  end if;

  v_blocked := false;
  begin
    update public.drivers set availability_status = 'online' where user_id = auth.uid();
  exception when raise_exception then
    if sqlstate = 'P0001' and sqlerrm = 'Only approved active drivers can go online.' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then raise exception 'TEST FAIL: unapproved driver went online'; end if;

  v_blocked := false;
  begin
    perform public.accept_booking(current_setting('app.b_accept')::uuid);
  exception when raise_exception then
    if sqlstate = 'P0001' and sqlerrm = 'Only approved active drivers can accept bookings.' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then raise exception 'TEST FAIL: unapproved driver accepted Pending booking'; end if;

  v_blocked := false;
  begin
    perform public.reject_booking(current_setting('app.b_reject')::uuid, 'Unapproved');
  exception when raise_exception then
    if sqlstate = 'P0001' and sqlerrm = 'Only approved active drivers can reject bookings.' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then raise exception 'TEST FAIL: unapproved driver called reject_booking'; end if;
end $$;
reset role;
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claim.role', '', true);
select set_config('request.jwt.claims', '', true);

-- ----------------------------------------------------------------------------
-- TEST 5: Admin Approvals (Drivers 1, 2, 3), Inactive Service Access & Privilege Limits
-- ----------------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claim.sub', '44444444-4444-4444-4444-444444444444', true);
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claims', '{"sub":"44444444-4444-4444-4444-444444444444","role":"authenticated"}', true);

update public.drivers
set verification_status = 'approved'
where user_id in (
  '22222222-2222-2222-2222-222222222222',
  '33333333-3333-3333-3333-333333333333',
  '55555555-5555-5555-5555-555555555555'
);

do $$
declare
  v_blocked boolean;
  v_inactive_admin int;
begin
  if auth.uid() is distinct from '44444444-4444-4444-4444-444444444444'::uuid then
    raise exception 'TEST FAIL: Admin auth context mismatch (%)', auth.uid();
  end if;

  -- Admin CAN see inactive services
  select count(*) into v_inactive_admin from public.services where service_name = '__Test Inactive Service__';
  if v_inactive_admin <> 1 then
    raise exception 'TEST FAIL: admin expected 1 inactive service row, got %', v_inactive_admin;
  end if;

  -- Client-session admin cannot promote user to 'admin'
  v_blocked := false;
  begin
    update public.profiles set role = 'admin' where id = '11111111-1111-1111-1111-111111111111';
  exception when raise_exception then
    if sqlstate = 'P0001' and sqlerrm = 'Admin role must be granted directly via SQL Editor or server migration.' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then raise exception 'TEST FAIL: client-session admin granted admin role'; end if;

  -- Admin cannot DELETE bookings, or UPDATE/DELETE immutable audit/rejection tables
  v_blocked := false;
  begin
    delete from public.bookings;
  exception when insufficient_privilege then
    if sqlstate = '42501' and sqlerrm like 'permission denied for %' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then raise exception 'TEST FAIL: admin was allowed DELETE privilege on bookings'; end if;

  v_blocked := false;
  begin
    update public.booking_status_history set note = 'Admin tamper';
  exception when insufficient_privilege then
    if sqlstate = '42501' and sqlerrm like 'permission denied for %' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then raise exception 'TEST FAIL: admin was allowed UPDATE on booking_status_history'; end if;

  v_blocked := false;
  begin
    delete from public.booking_status_history;
  exception when insufficient_privilege then
    if sqlstate = '42501' and sqlerrm like 'permission denied for %' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then raise exception 'TEST FAIL: admin was allowed DELETE on booking_status_history'; end if;

  v_blocked := false;
  begin
    update public.booking_driver_rejections set rejection_reason = 'Admin tamper';
  exception when insufficient_privilege then
    if sqlstate = '42501' and sqlerrm like 'permission denied for %' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then raise exception 'TEST FAIL: admin was allowed UPDATE on booking_driver_rejections'; end if;

  v_blocked := false;
  begin
    delete from public.booking_driver_rejections;
  exception when insufficient_privilege then
    if sqlstate = '42501' and sqlerrm like 'permission denied for %' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then raise exception 'TEST FAIL: admin was allowed DELETE on booking_driver_rejections'; end if;
end $$;

reset role;
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claim.role', '', true);
select set_config('request.jwt.claims', '', true);

-- ----------------------------------------------------------------------------
-- TEST 6: Driver Online/Offline Enforcement, Invalid Transitions & Offline Completion
-- ----------------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', true);
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);

do $$
declare
  v_blocked boolean;
  v_visible int;
  v_rows int;
  v_b_acc uuid := current_setting('app.b_accept')::uuid;
  v_res public.bookings;
begin
  if auth.uid() is distinct from '22222222-2222-2222-2222-222222222222'::uuid then
    raise exception 'TEST FAIL: Driver 1 auth context mismatch (%)', auth.uid();
  end if;

  -- 6a. Approved BUT OFFLINE driver sees 0 Pending bookings & CANNOT accept
  select count(*) into v_visible from public.bookings where id = v_b_acc;
  if v_visible <> 0 then
    raise exception 'TEST FAIL: offline approved driver saw % Pending booking rows', v_visible;
  end if;

  v_blocked := false;
  begin
    perform public.accept_booking(v_b_acc);
  exception when raise_exception then
    if sqlstate = 'P0001' and sqlerrm = 'Driver must be online to accept Pending bookings.' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then raise exception 'TEST FAIL: approved offline driver accepted Pending booking'; end if;

  -- 6b. Driver 1 goes ONLINE -> sees and accepts v_b_acc
  update public.drivers set availability_status = 'online' where user_id = auth.uid();

  select * into v_res from public.accept_booking(v_b_acc);
  if v_res.status <> 'Accepted' or v_res.driver_id is null then
    raise exception 'TEST FAIL: online approved driver failed to accept Pending booking';
  end if;

  -- Invalid backward transition Accepted -> Pending must fail trigger
  v_blocked := false;
  begin
    update public.bookings set status = 'Pending' where id = v_b_acc;
  exception when raise_exception then
    if sqlstate = 'P0001' and sqlerrm = 'Invalid booking status transition from Accepted to Pending.' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then raise exception 'TEST FAIL: driver reverted Accepted booking back to Pending'; end if;

  -- 6c. Driver 1 goes OFFLINE AFTER accepting -> MUST still be able to complete assigned booking!
  update public.drivers set availability_status = 'offline' where user_id = auth.uid();
  update public.bookings set status = 'In Progress' where id = v_b_acc;
  update public.bookings set status = 'Completed' where id = v_b_acc returning * into v_res;

  if v_res.status <> 'Completed' then
    raise exception 'TEST FAIL: assigned driver going offline could not complete booking (status=%)', v_res.status;
  end if;

  -- Completed booking cannot transition backward via RLS USING (ROW_COUNT = 0)
  update public.bookings set status = 'In Progress' where id = v_b_acc;
  get diagnostics v_rows = row_count;
  if v_rows <> 0 then
    raise exception 'TEST FAIL: driver updated an already-Completed booking (% rows)', v_rows;
  end if;
end $$;

reset role;
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claim.role', '', true);
select set_config('request.jwt.claims', '', true);

-- ----------------------------------------------------------------------------
-- TEST 7: Multi-Driver Rejection, Privacy Isolation & Later Driver Acceptance
-- ----------------------------------------------------------------------------
-- 7a. Driver 1 goes back ONLINE, rejects v_b_reject, cannot reject twice, cannot accept it later
set local role authenticated;
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', true);
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);

update public.drivers set availability_status = 'online' where user_id = auth.uid();

do $$
declare
  v_blocked boolean;
  v_b_rej uuid := current_setting('app.b_reject')::uuid;
  v_b_done uuid := current_setting('app.b_accept')::uuid;
  v_rej public.booking_driver_rejections;
  v_visible int;
begin
  -- Direct UPDATE to bookings.status = 'Rejected' must fail BEFORE UPDATE trigger guard_booking_updates() (P0001)
  v_blocked := false;
  begin
    update public.bookings set status = 'Rejected' where id = v_b_rej;
  exception when raise_exception then
    if sqlstate = 'P0001'
       and sqlerrm = 'Pending bookings can only transition to Accepted by an eligible driver. Record rejections in booking_driver_rejections.' then
      v_blocked := true;
    else
      raise;
    end if;
  end;
  if not v_blocked then raise exception 'TEST FAIL: driver directly mutated bookings.status to Rejected'; end if;

  -- Direct INSERT into booking_driver_rejections on Completed booking (bypassing RPC) must fail
  v_blocked := false;
  begin
    insert into public.booking_driver_rejections (booking_id, driver_id, rejection_reason)
    values (v_b_done, public.current_driver_id(), 'Direct insert completed');
  exception when raise_exception then
    if sqlstate = 'P0001' and sqlerrm = 'Only unclaimed Pending bookings can be rejected.' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then raise exception 'TEST FAIL: allowed direct insert into booking_driver_rejections on Completed booking'; end if;

  -- Valid per-driver rejection via RPC
  select * into v_rej from public.reject_booking(v_b_rej, 'Too far from current route');
  if v_rej.booking_id <> v_b_rej or v_rej.rejection_reason <> 'Too far from current route' then
    raise exception 'TEST FAIL: reject_booking did not store rejection row';
  end if;

  -- Rejected booking excluded from Driver 1's view
  select count(*) into v_visible from public.bookings where id = v_b_rej;
  if v_visible <> 0 then
    raise exception 'TEST FAIL: rejected booking stayed visible to rejecting Driver 1';
  end if;

  -- Same driver CANNOT reject twice (unique_violation 23505)
  v_blocked := false;
  begin
    perform public.reject_booking(v_b_rej, 'Duplicate attempt');
  exception when unique_violation then
    if sqlstate = '23505' and sqlerrm like 'duplicate key value violates unique constraint%' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then raise exception 'TEST FAIL: Driver 1 rejected same booking twice'; end if;

  -- Same driver CANNOT accept a booking they rejected
  v_blocked := false;
  begin
    perform public.accept_booking(v_b_rej);
  exception when raise_exception then
    if sqlstate = 'P0001' and sqlerrm = 'Booking cannot be accepted because it was previously rejected by you.' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then raise exception 'TEST FAIL: Driver 1 accepted booking after rejecting it'; end if;

  -- Driver CANNOT reject an already-Completed booking
  v_blocked := false;
  begin
    perform public.reject_booking(v_b_done, 'Already completed');
  exception when raise_exception then
    if sqlstate = 'P0001' and sqlerrm = 'Only unclaimed Pending bookings can be rejected.' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then raise exception 'TEST FAIL: allowed rejecting a Completed booking'; end if;
end $$;
reset role;
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claim.role', '', true);
select set_config('request.jwt.claims', '', true);

-- 7b. Customer CANNOT read private rejection records and sees v_b_reject STILL Pending
set local role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', true);
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

do $$
declare
  v_status text;
  v_drv uuid;
  v_rej_cnt int;
begin
  select status, driver_id into v_status, v_drv
  from public.bookings
  where id = current_setting('app.b_reject')::uuid;

  if v_status <> 'Pending' or v_drv is not null then
    raise exception 'TEST FAIL: rejected booking became % / % instead of Pending / NULL', v_status, v_drv;
  end if;

  select count(*) into v_rej_cnt from public.booking_driver_rejections;
  if v_rej_cnt <> 0 then
    raise exception 'TEST FAIL: customer saw % private rejection rows', v_rej_cnt;
  end if;
end $$;
reset role;
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claim.role', '', true);
select set_config('request.jwt.claims', '', true);

-- 7c. Driver 2 goes ONLINE, sees 0 rows from Driver 1's rejections, ALSO rejects v_b_reject
set local role authenticated;
select set_config('request.jwt.claim.sub', '33333333-3333-3333-3333-333333333333', true);
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claims', '{"sub":"33333333-3333-3333-3333-333333333333","role":"authenticated"}', true);

update public.drivers set availability_status = 'online' where user_id = auth.uid();

do $$
declare
  v_b_rej uuid := current_setting('app.b_reject')::uuid;
  v_other_rej int;
  v_visible int;
begin
  select count(*) into v_other_rej from public.booking_driver_rejections;
  if v_other_rej <> 0 then
    raise exception 'TEST FAIL: Driver 2 read % rows of Driver 1 private rejections', v_other_rej;
  end if;

  select count(*) into v_visible from public.bookings where id = v_b_rej;
  if v_visible <> 1 then
    raise exception 'TEST FAIL: v_b_rej was hidden from Driver 2 after Driver 1 rejected it';
  end if;

  perform public.reject_booking(v_b_rej, 'Driver 2 busy');
end $$;
reset role;
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claim.role', '', true);
select set_config('request.jwt.claims', '', true);

-- 7d. Driver 3 goes ONLINE, sees v_b_reject still Pending, and ACCEPTS it -> Accepted booking cannot be rejected
set local role authenticated;
select set_config('request.jwt.claim.sub', '55555555-5555-5555-5555-555555555555', true);
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claims', '{"sub":"55555555-5555-5555-5555-555555555555","role":"authenticated"}', true);

update public.drivers set availability_status = 'online' where user_id = auth.uid();

do $$
declare
  v_blocked boolean;
  v_b_rej uuid := current_setting('app.b_reject')::uuid;
  v_acc public.bookings;
begin
  select * into v_acc from public.accept_booking(v_b_rej);
  if v_acc.status <> 'Accepted' or v_acc.driver_id is null then
    raise exception 'TEST FAIL: Driver 3 could not accept booking after Drivers 1 & 2 rejected';
  end if;

  v_blocked := false;
  begin
    perform public.reject_booking(v_b_rej, 'Already accepted');
  exception when raise_exception then
    if sqlstate = 'P0001' and sqlerrm = 'Only unclaimed Pending bookings can be rejected.' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then raise exception 'TEST FAIL: allowed rejecting an Accepted booking'; end if;
end $$;
reset role;
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claim.role', '', true);
select set_config('request.jwt.claims', '', true);

-- 7e. Admin audits both rejection rows and booking_status_history
set local role authenticated;
select set_config('request.jwt.claim.sub', '44444444-4444-4444-4444-444444444444', true);
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claims', '{"sub":"44444444-4444-4444-4444-444444444444","role":"authenticated"}', true);

do $$
declare
  v_rej_total int;
  v_hist_total int;
begin
  select count(*) into v_rej_total from public.booking_driver_rejections;
  if v_rej_total <> 2 then
    raise exception 'TEST FAIL: admin expected 2 rejection audit rows, got %', v_rej_total;
  end if;

  select count(*) into v_hist_total from public.booking_status_history;
  if v_hist_total < 6 then
    raise exception 'TEST FAIL: admin expected >= 6 booking history rows, got %', v_hist_total;
  end if;
end $$;

-- ----------------------------------------------------------------------------
-- TEST 8: Suspended Approved Driver Forced Offline & Blocked From Accepting
-- ----------------------------------------------------------------------------
-- Admin suspends Driver 3 (who was 'online' after Test 7d)
update public.profiles
set account_status = 'suspended'
where id = '55555555-5555-5555-5555-555555555555';

do $$
declare
  v_avail text;
begin
  select availability_status into v_avail
  from public.drivers
  where user_id = '55555555-5555-5555-5555-555555555555';

  if v_avail is distinct from 'offline' then
    raise exception 'TEST FAIL: suspending Driver 3 did not force availability_status offline (got %)', v_avail;
  end if;
end $$;

reset role;
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claim.role', '', true);
select set_config('request.jwt.claims', '', true);

-- Verify suspended Driver 3 cannot go online (drivers_update_self USING matches user_id = auth.uid(),
-- then BEFORE UPDATE trigger guard_driver_changes() raises P0001 and leaves availability_status = 'offline')
-- and cannot call accept_booking()
set local role authenticated;
select set_config('request.jwt.claim.sub', '55555555-5555-5555-5555-555555555555', true);
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claims', '{"sub":"55555555-5555-5555-5555-555555555555","role":"authenticated"}', true);

do $$
declare
  v_blocked boolean;
  v_avail_after text;
begin
  v_blocked := false;
  begin
    update public.drivers set availability_status = 'online' where user_id = auth.uid();
  exception when raise_exception then
    if sqlstate = 'P0001' and sqlerrm = 'Only approved active drivers can go online.' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then raise exception 'TEST FAIL: suspended driver went online'; end if;

  select availability_status into v_avail_after from public.drivers where user_id = auth.uid();
  if v_avail_after is distinct from 'offline' then
    raise exception 'TEST FAIL: suspended driver availability_status did not remain offline (got %)', v_avail_after;
  end if;

  v_blocked := false;
  begin
    perform public.accept_booking(current_setting('app.b_reject')::uuid);
  exception when raise_exception then
    if sqlstate = 'P0001' and sqlerrm = 'Only approved active drivers can accept bookings.' then v_blocked := true; else raise; end if;
  end;
  if not v_blocked then raise exception 'TEST FAIL: suspended driver executed accept_booking'; end if;
end $$;

reset role;
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claim.role', '', true);
select set_config('request.jwt.claims', '', true);
rollback;

-- ############################################################################
-- PART 2: TWO-SESSION CONCURRENCY TESTS (COMMITTED DISPOSABLE FIXTURES)
-- ############################################################################
-- Two separate persistent TCP database connections are REQUIRED because uncommitted
-- rows and open transactions (`BEGIN; ...` held paused while Session 2 blocks on
-- row locks) cannot cross separate `BEGIN; ... ROLLBACK;` runs or stateless HTTP calls.
--
-- IMPORTANT — How to Run Two Independent Database Connections Safely:
-- - DO NOT use Supabase Dashboard SQL Editor browser tabs for paused two-session
--   concurrency tests: each "Run" click executes over stateless HTTP/pooled requests
--   and does not guarantee a persistent open transaction held across clicks.
-- - USE 2 separate `psql` terminal sessions (or 2 IDE SQL consoles in Manual
--   Commit mode) connected via Supabase Direct Connection or Session Pooler (port 5432),
--   NOT Transaction Pooler (port 6543).
-- - Run Step A (Idempotent Setup), execute Scenarios B through E across Session 1
--   and Session 2, and always run Step F (Scoped Cleanup) afterward.
--
-- Note on Auth Context in Two-Session Manual Runs:
-- Every session snippet sets ALL THREE JWT settings (`request.jwt.claim.sub`,
-- `request.jwt.claim.role`, and `request.jwt.claims`) locally for the
-- transaction so `auth.uid()` and `auth.role()` resolve reliably on Supabase.
--
-- ----------------------------------------------------------------------------
-- STEP A: IDEMPOTENT COMMITTED DISPOSABLE FIXTURES (Run as SQL Editor / postgres)
-- ----------------------------------------------------------------------------
-- Safe to re-run even after aborted/partial concurrency runs:
-- 1. Ensures disposable auth.users exist without touching any real users.
-- 2. Restores disposable public.profiles to exact active customer/driver states.
-- 3. Restores disposable public.drivers to approved + online ONLY for active driver profiles.
-- 4. Deletes any stale bookings/rejections/history owned by disposable UUIDs and recreates b0000001..5 cleanly.
--
-- begin;
-- insert into auth.users (id, email, raw_user_meta_data, aud, role) values
--   ('c0000001-0000-0000-0000-000000000001', 'race_cust@test.local', '{"full_name":"Race Cust","phone":"9990000001","role":"customer"}'::jsonb, 'authenticated', 'authenticated'),
--   ('d0000001-0000-0000-0000-000000000001', 'race_drv1@test.local', '{"full_name":"Race Drv1","phone":"9990000002","role":"driver"}'::jsonb,   'authenticated', 'authenticated'),
--   ('d0000002-0000-0000-0000-000000000002', 'race_drv2@test.local', '{"full_name":"Race Drv2","phone":"9990000003","role":"driver"}'::jsonb,   'authenticated', 'authenticated')
-- on conflict (id) do nothing;
--
-- -- Restore exact active profiles (handles prior aborted runs where profiles were modified or deleted)
-- insert into public.profiles (id, full_name, phone, email, role, account_status) values
--   ('c0000001-0000-0000-0000-000000000001', 'Race Cust', '9990000001', 'race_cust@test.local', 'customer', 'active'),
--   ('d0000001-0000-0000-0000-000000000001', 'Race Drv1', '9990000002', 'race_drv1@test.local', 'driver',   'active'),
--   ('d0000002-0000-0000-0000-000000000002', 'Race Drv2', '9990000003', 'race_drv2@test.local', 'driver',   'active')
-- on conflict (id) do update
-- set full_name      = excluded.full_name,
--     phone          = excluded.phone,
--     email          = excluded.email,
--     role           = excluded.role,
--     account_status = excluded.account_status;
--
-- -- Restore drivers AFTER active driver profiles are guaranteed, setting approved/online only when active
-- insert into public.drivers (user_id, city, vehicle_type, vehicle_number, vehicle_capacity, verification_status, availability_status)
-- select
--   v.user_id,
--   v.city,
--   v.vehicle_type,
--   v.vehicle_number,
--   v.vehicle_capacity,
--   case when p.account_status = 'active' and p.role = 'driver' then 'approved' else 'pending' end,
--   case when p.account_status = 'active' and p.role = 'driver' then 'online'   else 'offline' end
-- from (
--   values
--     ('d0000001-0000-0000-0000-000000000001'::uuid, 'Austin', 'Flatbed',    'RACE-1', '2 Tons'),
--     ('d0000002-0000-0000-0000-000000000002'::uuid, 'Austin', 'Wheel-Lift', 'RACE-2', '2 Tons')
-- ) as v(user_id, city, vehicle_type, vehicle_number, vehicle_capacity)
-- join public.profiles p on p.id = v.user_id
-- on conflict (user_id) do update
-- set city                = excluded.city,
--     vehicle_type        = excluded.vehicle_type,
--     vehicle_number      = excluded.vehicle_number,
--     vehicle_capacity    = excluded.vehicle_capacity,
--     verification_status = excluded.verification_status,
--     availability_status = excluded.availability_status;
--
-- -- Assert disposable fixture profiles & drivers are in exact expected active/online state
-- do $$
-- declare
--   v_ready_drivers int;
--   v_cust_ok boolean;
-- begin
--   select exists (
--     select 1 from public.profiles
--     where id = 'c0000001-0000-0000-0000-000000000001'
--       and role = 'customer'
--       and account_status = 'active'
--   ) into v_cust_ok;
--
--   select count(*) into v_ready_drivers
--   from public.drivers d
--   join public.profiles p on p.id = d.user_id
--   where d.user_id in ('d0000001-0000-0000-0000-000000000001', 'd0000002-0000-0000-0000-000000000002')
--     and p.role = 'driver'
--     and p.account_status = 'active'
--     and d.verification_status = 'approved'
--     and d.availability_status = 'online';
--
--   if not v_cust_ok or v_ready_drivers <> 2 then
--     raise exception 'TEST FAIL: Part 2 fixture setup incomplete (cust_ok=%, ready_drivers=%)', v_cust_ok, v_ready_drivers;
--   end if;
-- end $$;
--
-- -- Remove stale disposable bookings & child rows strictly scoped to test UUIDs and disposable CTA-RACE codes
-- -- (CTA-RACE1..5 never collide with sequence-generated CTA-4830+ codes; deletes cascade rejections & history)
-- delete from public.bookings
-- where id in (
--   'b0000001-0000-0000-0000-000000000001',
--   'b0000002-0000-0000-0000-000000000002',
--   'b0000003-0000-0000-0000-000000000003',
--   'b0000004-0000-0000-0000-000000000004',
--   'b0000005-0000-0000-0000-000000000005'
-- )
--    or customer_id = 'c0000001-0000-0000-0000-000000000001'
--    or booking_code in ('CTA-RACE1', 'CTA-RACE2', 'CTA-RACE3', 'CTA-RACE4', 'CTA-RACE5');
--
-- insert into public.bookings (id, booking_code, customer_id, service, pickup_location, drop_location, vehicle_type, car_model, status) values
--   ('b0000001-0000-0000-0000-000000000001', 'CTA-RACE1', 'c0000001-0000-0000-0000-000000000001', 'Car Towing', 'Gate 1', 'Shop 1', 'Sedan', 'Civic',  'Pending'),
--   ('b0000002-0000-0000-0000-000000000002', 'CTA-RACE2', 'c0000001-0000-0000-0000-000000000001', 'Car Towing', 'Gate 2', 'Shop 2', 'SUV',   'RAV4',   'Pending'),
--   ('b0000003-0000-0000-0000-000000000003', 'CTA-RACE3', 'c0000001-0000-0000-0000-000000000001', 'Car Towing', 'Gate 3', 'Shop 3', 'Sedan', 'Accord', 'Pending'),
--   ('b0000004-0000-0000-0000-000000000004', 'CTA-RACE4', 'c0000001-0000-0000-0000-000000000001', 'Car Towing', 'Gate 4', 'Shop 4', 'SUV',   'CR-V',   'Pending'),
--   ('b0000005-0000-0000-0000-000000000005', 'CTA-RACE5', 'c0000001-0000-0000-0000-000000000001', 'Car Towing', 'Gate 5', 'Shop 5', 'Sedan', 'Camry',  'Pending');
-- commit;
--
-- ----------------------------------------------------------------------------
-- SCENARIO B: TWO DRIVERS SIMULTANEOUSLY ACCEPTING `b0000001`
-- ----------------------------------------------------------------------------
-- [Session 1 - Driver 1]:
--   begin;
--   set local role authenticated;
--   select set_config('request.jwt.claim.sub', 'd0000001-0000-0000-0000-000000000001', true);
--   select set_config('request.jwt.claim.role', 'authenticated', true);
--   select set_config('request.jwt.claims', '{"sub":"d0000001-0000-0000-0000-000000000001","role":"authenticated"}', true);
--   select * from public.accept_booking('b0000001-0000-0000-0000-000000000001');
--   -- PAUSE here before COMMIT while Session 2 runs.
--
-- [Session 2 - Driver 2]:
--   begin;
--   set local role authenticated;
--   select set_config('request.jwt.claim.sub', 'd0000002-0000-0000-0000-000000000002', true);
--   select set_config('request.jwt.claim.role', 'authenticated', true);
--   select set_config('request.jwt.claims', '{"sub":"d0000002-0000-0000-0000-000000000002","role":"authenticated"}', true);
--   select * from public.accept_booking('b0000001-0000-0000-0000-000000000001');
--   -- Expected: blocks on Session 1's FOR UPDATE row lock.
--
-- [Session 1]: commit;
--   -- Expected in Session 2: ERROR: Booking is no longer Pending or was already accepted by another driver.
-- [Session 2]: rollback;
--
-- ----------------------------------------------------------------------------
-- SCENARIO C1: ACCEPT FIRST, THEN CONCURRENT REJECT BY ANOTHER DRIVER (`b0000002`)
-- ----------------------------------------------------------------------------
-- [Session 1 - Driver 1 Accepts]:
--   begin;
--   set local role authenticated;
--   select set_config('request.jwt.claim.sub', 'd0000001-0000-0000-0000-000000000001', true);
--   select set_config('request.jwt.claim.role', 'authenticated', true);
--   select set_config('request.jwt.claims', '{"sub":"d0000001-0000-0000-0000-000000000001","role":"authenticated"}', true);
--   select * from public.accept_booking('b0000002-0000-0000-0000-000000000002');
--   -- PAUSE before commit.
--
-- [Session 2 - Driver 2 Rejects concurrently]:
--   begin;
--   set local role authenticated;
--   select set_config('request.jwt.claim.sub', 'd0000002-0000-0000-0000-000000000002', true);
--   select set_config('request.jwt.claim.role', 'authenticated', true);
--   select set_config('request.jwt.claims', '{"sub":"d0000002-0000-0000-0000-000000000002","role":"authenticated"}', true);
--   select * from public.reject_booking('b0000002-0000-0000-0000-000000000002', 'Concurrent test');
--   -- Expected: blocks on `SELECT ... FOR SHARE` in guard_booking_rejection_insert().
--
-- [Session 1]: commit;
--   -- Expected in Session 2: ERROR: Only unclaimed Pending bookings can be rejected.
-- [Session 2]: rollback;
--
-- ----------------------------------------------------------------------------
-- SCENARIO C2: REJECT FIRST, THEN CONCURRENT ACCEPT BY ANOTHER DRIVER (`b0000003`)
-- ----------------------------------------------------------------------------
-- [Session 1 - Driver 1 Rejects]:
--   begin;
--   set local role authenticated;
--   select set_config('request.jwt.claim.sub', 'd0000001-0000-0000-0000-000000000001', true);
--   select set_config('request.jwt.claim.role', 'authenticated', true);
--   select set_config('request.jwt.claims', '{"sub":"d0000001-0000-0000-0000-000000000001","role":"authenticated"}', true);
--   select * from public.reject_booking('b0000003-0000-0000-0000-000000000003', 'Too far');
--   -- PAUSE before commit.
--
-- [Session 2 - Driver 2 Accepts simultaneously]:
--   begin;
--   set local role authenticated;
--   select set_config('request.jwt.claim.sub', 'd0000002-0000-0000-0000-000000000002', true);
--   select set_config('request.jwt.claim.role', 'authenticated', true);
--   select set_config('request.jwt.claims', '{"sub":"d0000002-0000-0000-0000-000000000002","role":"authenticated"}', true);
--   select * from public.accept_booking('b0000003-0000-0000-0000-000000000003');
--   -- Expected: Step 1 (SELECT ... FOR UPDATE) waits on Session 1's FOR SHARE lock.
--
-- [Session 1]: commit;
--   -- Expected in Session 2: SUCCEEDS! Booking is Accepted by Driver 2.
-- [Session 2]: commit;
--
-- ----------------------------------------------------------------------------
-- SCENARIO D1: SAME DRIVER CONCURRENT REJECT FIRST + ACCEPT (`b0000004`)
-- ----------------------------------------------------------------------------
-- [Session 1 - Driver 1 Rejects]:
--   begin;
--   set local role authenticated;
--   select set_config('request.jwt.claim.sub', 'd0000001-0000-0000-0000-000000000001', true);
--   select set_config('request.jwt.claim.role', 'authenticated', true);
--   select set_config('request.jwt.claims', '{"sub":"d0000001-0000-0000-0000-000000000001","role":"authenticated"}', true);
--   select * from public.reject_booking('b0000004-0000-0000-0000-000000000004', 'Same-driver race');
--   -- PAUSE before commit.
--
-- [Session 2 - SAME Driver 1 Accepts simultaneously]:
--   begin;
--   set local role authenticated;
--   select set_config('request.jwt.claim.sub', 'd0000001-0000-0000-0000-000000000001', true);
--   select set_config('request.jwt.claim.role', 'authenticated', true);
--   select set_config('request.jwt.claims', '{"sub":"d0000001-0000-0000-0000-000000000001","role":"authenticated"}', true);
--   select * from public.accept_booking('b0000004-0000-0000-0000-000000000004');
--   -- Expected: Step 1 (SELECT ... FOR UPDATE) waits on Session 1's FOR SHARE lock.
--
-- [Session 1]: commit;
--   -- Expected in Session 2: Step 2 sees committed rejection row on fresh snapshot and raises:
--   --   ERROR: Booking cannot be accepted because it was previously rejected by you.
-- [Session 2]: rollback;
--
-- ----------------------------------------------------------------------------
-- SCENARIO D2: SAME DRIVER CONCURRENT ACCEPT FIRST + REJECT (`b0000005`)
-- ----------------------------------------------------------------------------
-- [Session 1 - Driver 1 Accepts]:
--   begin;
--   set local role authenticated;
--   select set_config('request.jwt.claim.sub', 'd0000001-0000-0000-0000-000000000001', true);
--   select set_config('request.jwt.claim.role', 'authenticated', true);
--   select set_config('request.jwt.claims', '{"sub":"d0000001-0000-0000-0000-000000000001","role":"authenticated"}', true);
--   select * from public.accept_booking('b0000005-0000-0000-0000-000000000005');
--   -- PAUSE before commit.
--
-- [Session 2 - SAME Driver 1 Rejects simultaneously]:
--   begin;
--   set local role authenticated;
--   select set_config('request.jwt.claim.sub', 'd0000001-0000-0000-0000-000000000001', true);
--   select set_config('request.jwt.claim.role', 'authenticated', true);
--   select set_config('request.jwt.claims', '{"sub":"d0000001-0000-0000-0000-000000000001","role":"authenticated"}', true);
--   select * from public.reject_booking('b0000005-0000-0000-0000-000000000005', 'Same-driver late reject');
--   -- Expected: blocks on FOR UPDATE held by Session 1.
--
-- [Session 1]: commit;
--   -- Expected in Session 2: ERROR: Only unclaimed Pending bookings can be rejected.
-- [Session 2]: rollback;
--
-- ----------------------------------------------------------------------------
-- SCENARIO E: REJECTED DRIVER CANNOT ACCEPT AFTERWARD, OTHER DRIVER CAN (`b0000004`)
-- ----------------------------------------------------------------------------
-- -- Since `b0000004` was rejected by Driver 1 in Scenario D1 and remains Pending:
-- -- 1. Driver 1 calls (with Driver 1 JWT claims):
-- --      select * from public.accept_booking('b0000004-0000-0000-0000-000000000004');
-- --    Expected ERROR: Booking cannot be accepted because it was previously rejected by you.
-- -- 2. Driver 2 calls (with Driver 2 JWT claims):
-- --      select * from public.accept_booking('b0000004-0000-0000-0000-000000000004');
-- --    Expected: SUCCEEDS (`status = 'Accepted'`, `driver_id = Driver 2`).
--
-- ----------------------------------------------------------------------------
-- STEP F: CLEANUP DISPOSABLE CONCURRENCY FIXTURES (Strictly Scoped by UUID)
-- ----------------------------------------------------------------------------
-- begin;
-- delete from public.bookings
-- where id in (
--   'b0000001-0000-0000-0000-000000000001',
--   'b0000002-0000-0000-0000-000000000002',
--   'b0000003-0000-0000-0000-000000000003',
--   'b0000004-0000-0000-0000-000000000004',
--   'b0000005-0000-0000-0000-000000000005'
-- )
--    or customer_id = 'c0000001-0000-0000-0000-000000000001';
--
-- delete from public.drivers
-- where user_id in (
--   'd0000001-0000-0000-0000-000000000001',
--   'd0000002-0000-0000-0000-000000000002'
-- );
--
-- delete from public.profiles
-- where id in (
--   'c0000001-0000-0000-0000-000000000001',
--   'd0000001-0000-0000-0000-000000000001',
--   'd0000002-0000-0000-0000-000000000002'
-- );
--
-- delete from auth.users
-- where id in (
--   'c0000001-0000-0000-0000-000000000001',
--   'd0000001-0000-0000-0000-000000000001',
--   'd0000002-0000-0000-0000-000000000002'
-- );
-- commit;
