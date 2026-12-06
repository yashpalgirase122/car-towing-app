-- ============================================================================
-- CAR TOWING APP - Rollback for Migration 202612050001
-- Safely removes pricing, payment, webhook deduplication & driver earnings objects
-- without altering existing schema.sql tables or records.
-- ============================================================================

drop trigger if exists trg_sync_earnings_on_payment_update on public.payments;
drop trigger if exists trg_sync_financials_on_booking_update on public.bookings;
drop trigger if exists trg_log_platform_settings_audit on public.platform_settings;
drop trigger if exists trg_guard_service_pricing_changes on public.service_pricing;
drop trigger if exists trg_guard_service_pricing_delete on public.service_pricing;

drop function if exists public.sync_earnings_on_payment_update();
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
