# Final Security Audit & Verification Report — CAR TOWING APP

> **Execution State**: Your Supabase project exists, **no SQL has been executed against it**, and the frontend remains in **Demo Mode** (`mode: 'demo'`, not connected to Supabase). Local static checks ran against the repository files; all PostgreSQL runtime and two-session concurrency tests in [supabase/verification_tests.sql](./supabase/verification_tests.sql) still require execution against your live Supabase database.

---

## 1. Exact Schema Inventory Verified Against [supabase/schema.sql](./supabase/schema.sql)

### A. RLS-Enabled Tables (6 Tables)
1. `public.profiles` (`ENABLE ROW LEVEL SECURITY`)
2. `public.drivers` (`ENABLE ROW LEVEL SECURITY`)
3. `public.services` (`ENABLE ROW LEVEL SECURITY`, `service_name text unique not null`)
4. `public.bookings` (`ENABLE ROW LEVEL SECURITY`)
5. `public.booking_status_history` (`ENABLE ROW LEVEL SECURITY`)
6. `public.booking_driver_rejections` (`ENABLE ROW LEVEL SECURITY`, `unique (booking_id, driver_id)`)

### B. Exact `CREATE POLICY` Count: **21 Policies**
- `public.profiles` (**4**): `profiles_select_own_or_admin`, `profiles_insert_self`, `profiles_update_self`, `profiles_admin_update_all` (all `to authenticated`; non-recursive)
- `public.drivers` (**4**): `drivers_select_policy`, `drivers_insert_self`, `drivers_update_self`, `drivers_admin_update_all` (all `to authenticated`; non-recursive)
- `public.services` (**5**): `services_anon_read_active` (`to anon`), `services_auth_read`, `services_admin_insert`, `services_admin_update`, `services_admin_delete` (`to authenticated`)
- `public.bookings` (**5**): `bookings_select_policy`, `bookings_customer_insert`, `bookings_customer_cancel_pending`, `bookings_driver_update`, `bookings_admin_update` (`to authenticated`)
- `public.booking_driver_rejections` (**2**): `bdr_select_own_or_admin`, `bdr_driver_insert` (`to authenticated`; private to rejecting driver + admin)
- `public.booking_status_history` (**1**): `booking_history_select_policy` (`to authenticated`; read-only)

### C. Explicit Table & Sequence Privileges
- All table privileges revoked first from `public, anon, authenticated` across all 6 tables (`revoke all on table ... from public, anon, authenticated;`).
- `anon`: `SELECT` only on `public.services` (`services_anon_read_active` filters `is_active = true`).
- `authenticated`: `SELECT/INSERT/UPDATE` on `profiles`, `drivers`, `bookings` (no `DELETE`); `SELECT/INSERT` on `booking_driver_rejections` (no `UPDATE/DELETE`); `SELECT` only on `booking_status_history`; `SELECT/INSERT/UPDATE/DELETE` on `services` (guarded by `is_admin()`).
- `public.booking_code_seq`: `REVOKE ALL ... FROM public, anon, authenticated;` (`prepare_booking_insert()` generates booking codes as `SECURITY DEFINER`).

### D. Function Security & `SECURITY DEFINER` Audit
- **Helper Functions** (`SECURITY DEFINER`, `set search_path = public, pg_temp`, revoked from `public, anon`, granted to `authenticated`):
  1. `public.is_admin()`
  2. `public.is_active_customer()`
  3. `public.current_driver_id()` *(approved, active driver regardless of `online`/`offline`, allowing completion of assigned bookings while offline)*
  4. `public.is_online_approved_driver()` *(enforces `availability_status = 'online'` before viewing, accepting, or rejecting `Pending` bookings)*
- **RPC Functions** (`SECURITY INVOKER`, `set search_path = public, pg_temp`, revoked from `public, anon`, granted to `authenticated`):
  1. `public.accept_booking(p_booking_id uuid)`
  2. `public.reject_booking(p_booking_id uuid, p_reason text default null)`
- **Trigger Functions** (`SECURITY DEFINER`, `set search_path = public, pg_temp`, revoked from `public, anon, authenticated`):
  1. `public.handle_new_user()` (`on_auth_user_created` on `auth.users`)
  2. `public.guard_profile_changes()` (`trg_guard_profile_changes` — blocks self-escalation, blocks client-session admin promotion, forces `drivers.availability_status = 'offline'` on suspension or role change)
  3. `public.guard_driver_changes()` (`trg_guard_driver_changes` — blocks self-approval, blocks offline/unapproved/suspended drivers going online)
  4. `public.prepare_booking_insert()` (`trg_prepare_booking_insert`)
  5. `public.guard_booking_updates()` (`trg_guard_booking_updates` — enforces immutable core columns, strict state transitions, online/approved accept rules, per-driver rejection checks)
  6. `public.log_booking_status_change()` (`trg_log_booking_status_change`)
  7. `public.guard_booking_rejection_insert()` (`trg_guard_booking_rejection` — locks booking row `FOR SHARE` and verifies `Pending` unclaimed state)

---

## 2. Concurrency & Test-Suite Corrections Verified Against `schema.sql`

1. **Consistent Locking Between `accept_booking()` and `reject_booking()`**:
   - `accept_booking(p_booking_id uuid)` acquires `SELECT * INTO v_booking FROM public.bookings WHERE id = p_booking_id FOR UPDATE;` first, then runs a separate `SELECT EXISTS (...) INTO v_already_rejected` query against `public.booking_driver_rejections` on a fresh `READ COMMITTED` snapshot after any lock wait, and only then executes `UPDATE public.bookings` under `SECURITY INVOKER` + RLS.
   - `guard_booking_rejection_insert()` locks `public.bookings` with `SELECT ... FOR SHARE`, allowing concurrent rejections by distinct drivers while serializing cleanly against `accept_booking()`'s `FOR UPDATE` lock.
2. **Authentication Claim Context & Clean Resets ([supabase/verification_tests.sql](./supabase/verification_tests.sql))**:
   - Every role switch in Part 1 and every Session 1 / Session 2 block in Part 2 now sets all three transaction-local GUC settings (`request.jwt.claim.sub`, `request.jwt.claim.role`, and `request.jwt.claims`), and Part 1 resets all three after each `reset role;` so no JWT claim leaks across test sections.
   - Added explicit `auth.uid()` and `auth.role()` assertions in `anon` (Test 2), Customer 1 & Customer 2 (Test 3), Admin (Test 5), and Driver 1 (Test 6).
3. **Seed Verification, Exact SQLSTATE Checks & Zero False-Positive Negative Assertions**:
   - **Pre-Check Seed Tests**: Verifies the `UNIQUE` constraint on `public.services(service_name)`, checks all 5 expected service names from [supabase/seed.sql](./supabase/seed.sql) (`Car Towing`, `Accident Recovery`, `Breakdown Assistance`, `Battery Jump Start`, `Flat Tyre Assistance`), separates the **single-row UPSERT test** from the **full 5-row `seed.sql` re-run test**, and keeps zero invented service prices.
   - Verified Part 1 contains exactly **38** nested `v_blocked` negative test blocks (`v_blocked := false;`, exact `SQLSTATE` checks for `'42501'` + `'permission denied for %'`, `'23505'` + duplicate-key message, and `'P0001'` + verbatim trigger/RPC error text, rethrowing unexpected errors via `else raise;`, and raising `TEST FAIL:` strictly outside every `exception` handler) plus explicit RLS zero-row / `ROW_COUNT = 0` checks.
   - Verified `TEST 7a` (`bookings.status = 'Rejected'`) raises `P0001` `'Pending bookings can only transition to Accepted by an eligible driver. Record rejections in booking_driver_rejections.'` via `guard_booking_updates()`, and `TEST 8` verifies `drivers_update_self` `USING (auth.uid() = user_id)` reaches BEFORE UPDATE trigger `guard_driver_changes()` raising `P0001` `'Only approved active drivers can go online.'` while leaving `drivers.availability_status = 'offline'`.
   - Verified all `SELECT * INTO` / `RETURNING ... INTO` targets in Part 1 match `accept_booking(uuid)` (`returns public.bookings`), `reject_booking(uuid, text)` (`returns public.booking_driver_rejections`), and `public.bookings` column types.
4. **Idempotent Setup, Collision-Free Fixtures & Two-Session Instructions in Part 2**:
   - Part 2 **Step A** is fully idempotent across partial/aborted runs: it creates missing disposable `auth.users` (`on conflict (id) do nothing`), explicitly restores disposable `public.profiles` (`c0000001` as active `customer`, `d0000001` & `d0000002` as active `driver`), restores `public.drivers` to `approved`/`online` **only when** the joined profile has `account_status = 'active'` and `role = 'driver'`, asserts the ready state, and clears `b0000001..5`, `customer_id = 'c0000001-...'`, and disposable codes `CTA-RACE1..5` (which cannot collide with sequence-generated `CTA-4830+`) before recreating all 5 `'Pending'` test bookings.
   - Part 2 **Step F** deletes only bookings, drivers, profiles, and auth users matching the disposable test UUIDs (`c0000001-...`, `d0000001-...`, `d0000002-...`, `b0000001..5`) in strict foreign-key order (`bookings` -> `drivers` -> `profiles` -> `auth.users`).
   - **Two-Connection Requirement**: Part 2 concurrency tests require **2 persistent TCP PostgreSQL connections** (such as 2 `psql` terminals or 2 IDE SQL consoles in manual-commit mode using Direct Connection or Session Pooler port `5432`, **not** Transaction Pooler `6543` and **not** Supabase Dashboard SQL Editor browser tabs, which use stateless HTTP queries and do not guarantee open paused transactions across runs).

---

## 3. Static Checks Executed Locally vs. Live Supabase Tests Pending

### A. Static Checks Executed Locally
1. **JS Syntax (`node --check`)**: Verified `app.js`, `services/data-adapter.js`, `services/supabase-client.js`, and `supabase/config.example.js`.
2. **Static SQL & Audit Validator (`verify_sql.js`)**: Verified balanced `$$`/quotes/parentheses across `schema.sql`, `seed.sql`, and `verification_tests.sql`; 6 RLS-enabled tables; 21 non-recursive RLS policies; explicit `REVOKE`/`GRANT` rules; 3-step `FOR UPDATE` flow in `accept_booking()`; `FOR SHARE` lock in `guard_booking_rejection_insert()`; all **38** nested `v_blocked` negative blocks free of `TEST FAIL` with exact `sqlstate` verification; Part 1 JWT resets, `TEST 7a` / `TEST 8` exact assertions, and Part 2 fully commented until manual execution; all 5 concurrency scenarios + idempotent Step A + scoped Step F; zero invented prices/columns; and no live `supabase/config.js` credential file.
3. **Frontend Demo Mode Flow Check (`verify_flows.js`)**: Verified Demo Mode Customer, Driver, and Admin prototype flows remain intact.

*(No SQL was executed against PostgreSQL or Supabase locally because `psql` is not installed and live execution was intentionally withheld.)*

### B. Live Runtime & Two-Session Concurrency Tests Requiring Supabase Execution
1. **Part 1 (`verification_tests.sql`, rollback-safe `BEGIN; ... ROLLBACK;`)**: Runs Pre-check (seed `UNIQUE` + single-row UPSERT + full 5-row seed re-run) and Tests 1–8 cleanly inside a single transaction.
2. **Part 2 (`verification_tests.sql`, committed disposable fixtures across 2 persistent TCP `psql` / Direct-or-Session-Pooler `5432` connections)**:
   - **Scenario B**: Two drivers simultaneously calling `accept_booking('b0000001-...')`.
   - **Scenario C1**: Accept first, then concurrent reject by another driver (`b0000002-...`).
   - **Scenario C2**: Reject first, then concurrent accept by another driver (`b0000003-...`).
   - **Scenario D1 & D2**: Same driver attempting concurrent reject+accept (`b0000004-...`) and concurrent accept+reject (`b0000005-...`).
   - **Scenario E**: Rejected driver blocked from accepting `b0000004-...` afterward, while Driver 2 succeeds.

---

## 4. Exact Safe Execution Order in Supabase

1. Execute [supabase/schema.sql](./supabase/schema.sql) in the Supabase SQL Editor.
2. Execute [supabase/seed.sql](./supabase/seed.sql) in the Supabase SQL Editor.
3. Execute **Part 1** (`begin;` through `rollback;`) of [supabase/verification_tests.sql](./supabase/verification_tests.sql) as a single run.
4. For **Part 2**, run **Step A** (committed setup), open **2 independent persistent TCP PostgreSQL connections** (2 `psql` terminals or IDE consoles in manual-commit mode connected via Supabase Direct Connection or Session Pooler port `5432`), execute **Scenarios B, C1, C2, D1, D2, and E** in order, and finish by running **Step F** (cleanup).

---

## 5. Known Limitations

- PostgreSQL multi-session row locking (`FOR UPDATE` vs `FOR SHARE` and `READ COMMITTED` statement snapshots) cannot be tested inside a single rollback-only transaction (`BEGIN; ... ROLLBACK;`) or via stateless HTTP queries in Supabase Dashboard SQL Editor browser tabs; Part 2 requires two persistent direct/session-mode TCP connections (`5432`).
- If a Part 2 run aborts midway, disposable test rows (`c0000001-...`, `d0000001-...`, `d0000002-...`, `b0000001..5`) remain committed until **Step F** (or an idempotent **Step A** re-run + **Step F**) is executed.
- Because `psql` is not installed locally and live SQL execution is disallowed prior to readiness, runtime PostgreSQL behavior and concurrency locks remain unexecuted until run against the live Supabase instance.
