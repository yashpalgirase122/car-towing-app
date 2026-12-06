-- ============================================================================
-- CAR TOWING APP - Initial Service Catalog Seed (Free Tier Safe)
-- ============================================================================
-- Idempotent: Safe to execute more than once (relies on the UNIQUE constraint
-- on public.services(service_name) defined in supabase/schema.sql).
-- Note: Does not invent actual service prices or assume any currency.
-- ============================================================================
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
