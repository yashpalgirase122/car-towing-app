-- ============================================================================
-- CAR TOWING APP - Migration 202612060004
-- Add Payout Notification Event Types (payout_initiated, payout_completed,
-- payout_failed) to deduplicated booking_notifications_log.
-- ============================================================================

alter table public.booking_notifications_log
  drop constraint if exists booking_notifications_log_event_type_check;

alter table public.booking_notifications_log
  add constraint booking_notifications_log_event_type_check
  check (
    event_type in (
      'new_booking',
      'driver_assigned',
      'booking_taken',
      'booking_cancelled',
      'payout_initiated',
      'payout_completed',
      'payout_failed'
    )
  );
