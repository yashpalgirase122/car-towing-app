# Supabase Free-Tier Backend Setup & Verification Guide — CAR TOWING APP

> **Current Status**: The frontend runs in **Demo Mode** (`mode: 'demo'` in [config.example.js](./config.example.js), using local `sessionStorage`). No SQL has been executed against your Supabase project yet, and live Supabase is **not** connected.

---

## 1. Consistent SQL File Overview (Creation Order, Security & Permissions)

1. **[schema.sql](./schema.sql)** *(Run 1st)* — Creates objects in dependency order:
   - Extension `pgcrypto`
   - 6 RLS-enabled tables in FK order: `public.profiles` → `public.drivers` → `public.services` (`UNIQUE NOT NULL` on `service_name`) → `public.bookings` → `public.booking_status_history` → `public.booking_driver_rejections` (`UNIQUE (booking_id, driver_id)`)
   - 9 indexes across lookup and audit paths
   - 4 non-recursive `SECURITY DEFINER` helpers (`is_admin()`, `is_active_customer()`, `current_driver_id()`, `is_online_approved_driver()`) with `set search_path = public, pg_temp`
   - Auth trigger `handle_new_user()` (`on_auth_user_created` on `auth.users`)
   - Sequence `public.booking_code_seq` (`start 4830`, revoked from `public, anon, authenticated`) and 6 trigger guards/loggers (`guard_profile_changes()`, `guard_driver_changes()`, `prepare_booking_insert()`, `guard_booking_updates()`, `log_booking_status_change()`, `guard_booking_rejection_insert()`)
   - 2 `SECURITY INVOKER` RPCs (`accept_booking(uuid)` using `FOR UPDATE` + separate `READ COMMITTED` rejection check, `reject_booking(uuid, text)` using `FOR SHARE` via trigger)
   - Least-privilege ACLs (`revoke all on table ... from public, anon, authenticated;` followed by granular `grant`s) and **21 non-recursive RLS policies**
2. **[seed.sql](./seed.sql)** *(Run 2nd)* — Idempotently seeds the 5 towing/roadside services (`Car Towing`, `Accident Recovery`, `Breakdown Assistance`, `Battery Jump Start`, `Flat Tyre Assistance`) using `on conflict (service_name) do update` with zero invented prices.
3. **[verification_tests.sql](./verification_tests.sql)** *(Run 3rd)* — Strictly separated into 4 stages:
   - **Part 1 (`BEGIN; ... ROLLBACK;`)**: Single-session, zero-side-effect tests (seed `UNIQUE` + single-row UPSERT + full 5-row seed re-run, auth metadata role sanitization, `anon` checks, customer/driver/admin RBAC & RLS isolation, online/offline enforcement, multi-driver rejections, and Test 8 suspended-driver locks).
   - **Part 2 — Step A (Disposable Fixture Setup)**: Idempotently creates/restores only disposable `@test.local` fixtures and `'Pending'` bookings `b0000001..5`.
   - **Part 2 — Scenarios B, C1, C2, D1, D2 & E (Two-Session Concurrency Tests)**: Tests race conditions across two independent database connections.
   - **Part 2 — Step F (Disposable Fixture Cleanup)**: Deletes only the disposable test bookings, drivers, profiles, and auth users by UUID.

---

## 2. Step-by-Step First Manual Setup in Supabase

### Step 1: Open the Supabase SQL Editor
1. Sign in to your Supabase dashboard and select your **CAR TOWING APP** project.
2. In the left navigation sidebar, click **SQL Editor**.
3. Click **+ New query** to open a blank query tab.

### Step 2: Run `supabase/schema.sql` First
1. Copy the entire contents of [schema.sql](./schema.sql) and paste it into the new query tab.
2. Click **Run** (or press `Ctrl+Enter`).
3. **Verify Result**:
   - **Success**: The bottom results pane displays **`Success. No rows returned`**.
   - **Error**: If you see `ERROR: ...`, stop and inspect the message before proceeding. *(If upgrading an older schema where tables already exist, `CREATE TABLE IF NOT EXISTS` does not alter existing columns—drop and recreate dev tables first or apply `ALTER TABLE`.)*

### Step 3: Run `supabase/seed.sql` Next
1. Click **+ New query** in the **SQL Editor**.
2. Copy the entire contents of [seed.sql](./seed.sql) and paste it into the query tab.
3. Click **Run**.
4. **Verify Result**:
   - **Success**: Displays **`Success. No rows returned`** (running it multiple times updates the same 5 rows with zero duplicates).
   - *(Optional check)* Run `select service_name, eta_label, is_active from public.services order by created_at;` to confirm all 5 services appear.

### Step 4: Run Safe Single-Transaction Tests (`Part 1` of `verification_tests.sql`)
1. Click **+ New query** in the **SQL Editor**.
2. Copy **Part 1** (`begin;` on line 15 through `rollback;` on line 1047) from [verification_tests.sql](./verification_tests.sql).
3. Click **Run**.
4. **How to Inspect Success or Errors**:
   - **Success**: Displays **`Success. No rows returned`** (or `ROLLBACK` notice). Every `TEST FAIL:` assertion passed and `rollback;` left zero test rows behind.
   - **Failure**: Any failing assertion stops immediately with `ERROR: TEST FAIL: ...` (or an unexpected PostgreSQL error) and automatically rolls back the transaction.

### Step 5: Run Two-Session Concurrency Tests (`Part 2` of `verification_tests.sql`)
> **Why SQL Editor Browser Tabs Do Not Work Here**: Supabase Dashboard SQL Editor tabs send stateless HTTP requests and do **not** guarantee a paused open `BEGIN;` transaction survives between separate **Run** clicks.

To test real row-level locking (`FOR UPDATE` vs. `FOR SHARE`):
1. Open **two independent persistent TCP PostgreSQL connections** (for example, 2 `psql` terminal windows or 2 desktop IDE consoles like DBeaver/pgAdmin in **Manual Commit** mode) connected via your project's **Direct Connection** or **Session Pooler** (port `5432`, **not** Transaction Pooler port `6543`).
2. **Step A (Setup)**: Copy the commented SQL in **Step A** (`begin;` through `commit;`), strip the leading `-- `, and run it once to create/restore the disposable fixtures.
3. **Scenarios B, C1, C2, D1, D2 & E**: Strip `-- ` per scenario and follow the `[Session 1]` pause -> `[Session 2]` lock wait -> `[Session 1]` `commit;` sequence across your two terminals, confirming Session 2 either blocks cleanly and raises the expected error or succeeds where intended.
4. **Step F (Cleanup)**: Copy **Step F** (`begin;` through `commit;`), strip the leading `-- `, and run it to remove all disposable concurrency rows.

---

## 3. Security Rules: What Must NEVER Be Pasted Into Frontend Code

- **NEVER** paste into `supabase/config.js`, `index.html`, `app.js`, or any `services/*.js` file:
  - `service_role` key or any secret (`sb_secret_*`) API key
  - Your Supabase PostgreSQL database password or `postgres://` connection string
  - Admin credentials or JWT signing secrets
- Keep [config.example.js](./config.example.js) as a template with `mode: 'demo'` and no real keys. When connecting the live app later, copy it to `supabase/config.js` (which is already listed in [`.gitignore`](../.gitignore)) containing **only** `supabaseUrl` and your public `anon` / publishable key.

---

## 4. Final Pre-Run Checklist (Zero Impact on Real User Data)

Confirm every item before executing [verification_tests.sql](./verification_tests.sql):

- [ ] **Part 1 runs inside `BEGIN; ... ROLLBACK;`**: All test users (`1111...`–`7777...`), bookings, rejections, history rows, and `__Test Inactive Service__` are rolled back automatically when Part 1 finishes.
- [ ] **Part 2 fixtures use strictly isolated identifiers**: Uses only fixed UUIDs (`c0000001-0000-0000-0000-000000000001`, `d0000001-...`, `d0000002-...`, `b0000001..5`), `@test.local` emails, synthetic phones (`9990000001`–`9990000003`), and booking codes `CTA-RACE1`..`CTA-RACE5` (distinct from numeric sequence codes `CTA-4830+`).
- [ ] **Step A and Step F never target real users**: All `INSERT`, `UPDATE`, and `DELETE` filters match only those exact disposable UUIDs, `customer_id = 'c0000001-...'`, or `booking_code in ('CTA-RACE1'...'CTA-RACE5')`.
- [ ] **Schema & seed remain unmodified by tests**: Running Part 1 and Part 2 (`Step A` -> `Scenarios B–E` -> `Step F`) leaves only the 5 seeded rows in `public.services` intact.
- [ ] **Frontend stays safe in Demo Mode**: `supabase/config.js` does not exist yet and [config.example.js](./config.example.js) remains at `mode: 'demo'`.
