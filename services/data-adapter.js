/**
 * CAR TOWING APP - Supabase Schema Mapping & Data Adapter
 * ---------------------------------------------------------------------------
 * Maps existing frontend demo objects to Supabase PostgreSQL table columns
 * without modifying the current UI or deleting demo mode functionality.
 *
 * No secret keys are stored here; reads public config from window.CAR_TOWING_CONFIG
 * only when mode === 'supabase'.
 */
(() => {
  'use strict';

  function parseLocationCoords(rawLocation) {
    if (typeof window !== 'undefined' && window.CarTowingBookingMap?.helpers?.parseLocationWithCoords) {
      return window.CarTowingBookingMap.helpers.parseLocationWithCoords(rawLocation);
    }
    const text = String(rawLocation || '').trim();
    const match = text.match(/^(.*?)\s*\((-?\d+(?:\.\d+)?),\s*(-?\d+(?:\.\d+)?)\)\s*$/);
    if (!match) return { address: text, coords: null };
    const lat = Number(match[2]);
    const lng = Number(match[3]);
    if (!Number.isFinite(lat) || !Number.isFinite(lng) || lat < -90 || lat > 90 || lng < -180 || lng > 180) {
      return { address: text, coords: null };
    }
    return {
      address: match[1].trim() || text,
      coords: { lat: Number(lat.toFixed(6)), lng: Number(lng.toFixed(6)) },
    };
  }

  const SUPABASE_MAPPING = {
    profiles: {
      table: 'profiles',
      toRow(user, role = 'customer') {
        const safeRole = role === 'driver' ? 'driver' : 'customer';
        return {
          full_name: user.fullName,
          phone: user.mobile || null,
          email: user.email || null,
          role: safeRole,
          account_status: 'active',
        };
      },
      toSelfUpdateRow(user) {
        return {
          full_name: user.fullName,
          phone: user.mobile || null,
        };
      },
      fromRow(row) {
        return {
          id: row.id,
          fullName: row.full_name,
          mobile: row.phone,
          displayMobile: row.phone,
          email: row.email || '',
          role: row.role,
          accountStatus: row.account_status === 'suspended' ? 'Suspended' : 'Active',
          createdAt: row.created_at,
        };
      },
    },

    drivers: {
      table: 'drivers',
      toRow(driver, userId) {
        return {
          user_id: userId,
          city: driver.city,
          vehicle_type: driver.vehicleType,
          vehicle_number: driver.vehiclePlate,
          vehicle_capacity: driver.vehicleCapacity,
          photo_url: driver.photoLabel || null,
          availability_status: 'offline',
          verification_status: 'pending',
        };
      },
      fromRow(row, profileRow = {}) {
        return {
          id: row.id,
          userId: row.user_id,
          fullName: profileRow.full_name || '',
          mobile: profileRow.phone || '',
          displayMobile: profileRow.phone || '',
          email: profileRow.email || '',
          city: row.city,
          vehicleType: row.vehicle_type,
          vehiclePlate: row.vehicle_number,
          vehicleCapacity: row.vehicle_capacity,
          photoLabel: row.photo_url || '',
          availability: row.availability_status === 'online' ? 'Online' : 'Offline',
          accountStatus: profileRow.account_status === 'suspended' ? 'Suspended' : 'Active',
          approvalStatus:
            row.verification_status === 'approved'
              ? 'Approved'
              : row.verification_status === 'rejected'
                ? 'Rejected'
                : 'Pending Review',
        };
      },
    },

    services: {
      table: 'services',
      toRow(svc) {
        return {
          service_name: svc.name,
          description: svc.description,
          eta_label: svc.eta,
          is_active: Boolean(svc.active),
        };
      },
      fromRow(row) {
        return {
          id: row.id,
          name: row.service_name,
          description: row.description,
          eta: row.eta_label || '15–20 min',
          active: Boolean(row.is_active),
        };
      },
    },

    bookings: {
      table: 'bookings',
      toRow(booking, customerId, driverId = null, serviceId = null) {
        return {
          booking_code: booking.id?.replace(/^#/, '') || null,
          customer_id: customerId,
          driver_id: driverId,
          service_id: serviceId,
          service: booking.service,
          pickup_location: booking.pickup,
          drop_location: booking.drop,
          vehicle_type: booking.vehicleType,
          car_model: booking.carModel,
          estimated_distance: booking.distance || null,
          status: booking.status || 'Pending',
        };
      },
      fromRow(row) {
        const parsedPickup = parseLocationCoords(row.pickup_location);
        const parsedDrop = parseLocationCoords(row.drop_location);
        return {
          uuid: row.id,
          id: row.booking_code ? `#${row.booking_code}` : row.id,
          bookingCode: row.booking_code || '',
          customerId: row.customer_id,
          driverId: row.driver_id,
          serviceId: row.service_id || null,
          service: row.service,
          pickup: row.pickup_location,
          drop: row.drop_location,
          pickupCoords: parsedPickup.coords,
          dropCoords: parsedDrop.coords,
          vehicleType: row.vehicle_type,
          carModel: row.car_model,
          distance: row.estimated_distance || null,
          status: row.status,
          servicePricePaise: row.service_price_paise ?? null,
          totalBillPaise: row.total_bill_paise ?? null,
          paymentMethod: row.payment_method || null,
          paymentStatus: row.payment_status || null,
          billSnapshot: row.bill_snapshot || null,
          time: row.created_at,
          updatedAt: row.updated_at || null,
        };
      },
    },

    bookingStatusHistory: {
      table: 'booking_status_history',
      fromRow(row) {
        return {
          id: row.id,
          bookingId: row.booking_id,
          previousStatus: row.previous_status,
          newStatus: row.new_status,
          changedBy: row.changed_by,
          changedByRole: row.changed_by_role,
          note: row.note,
          changedAt: row.changed_at,
        };
      },
    },

    bookingDriverRejections: {
      table: 'booking_driver_rejections',
      toRow(bookingId, driverId, reason = null) {
        return {
          booking_id: bookingId,
          driver_id: driverId,
          rejection_reason: reason || null,
        };
      },
      fromRow(row) {
        return {
          id: row.id,
          bookingId: row.booking_id,
          driverId: row.driver_id,
          rejectionReason: row.rejection_reason || '',
          rejectedAt: row.rejected_at,
        };
      },
    },

    platformSettings: {
      table: 'platform_settings',
      fromRow(row) {
        if (!row) return null;
        return {
          commissionPercent: Number(row.commission_percent ?? 25),
          cashEnabled: Boolean(row.cash_enabled ?? true),
          razorpayEnabled: Boolean(row.razorpay_enabled ?? true),
          currency: row.currency || 'INR',
          quoteTtlMinutes: Number(row.quote_ttl_minutes ?? 15),
          auditNote: row.audit_note || '',
          updatedBy: row.updated_by || null,
          updatedAt: row.updated_at || null,
        };
      },
    },

    servicePricing: {
      table: 'service_pricing',
      fromRow(row) {
        return {
          id: row.id,
          serviceId: row.service_id,
          vehicleCategory: row.vehicle_category,
          baseFarePaise: Number(row.base_fare_paise || 0),
          includedDistanceKm: Number(row.included_distance_km || 0),
          extraPerKmPaise: Number(row.extra_per_km_paise || 0),
          minimumFarePaise: Number(row.minimum_fare_paise || 0),
          waitingFreeMinutes: Number(row.waiting_free_minutes ?? 15),
          waitingChargePerMinPaise: Number(row.waiting_charge_per_min_paise || 0),
          permittedAdditionalCharges: Array.isArray(row.permitted_additional_charges)
            ? row.permitted_additional_charges
            : [],
          currency: row.currency || 'INR',
          active: Boolean(row.is_active),
          effectiveFrom: row.effective_from || null,
          effectiveUntil: row.effective_until || null,
          versionNumber: Number(row.version_number || 1),
          createdAt: row.created_at || null,
          updatedAt: row.updated_at || null,
        };
      },
    },

    bookingPriceQuotes: {
      table: 'booking_price_quotes',
      fromRow(row) {
        return {
          id: row.id,
          bookingId: row.booking_id || null,
          customerId: row.customer_id,
          serviceId: row.service_id,
          servicePricingId: row.service_pricing_id,
          serviceName: row.service_name_snapshot,
          vehicleCategory: row.vehicle_category,
          vehicleTypeLabel: row.vehicle_type_label,
          carModel: row.car_model,
          pickupLocation: row.pickup_location,
          dropLocation: row.drop_location,
          routeDistanceMeters: Number(row.route_distance_meters || 0),
          routeDurationSeconds: Number(row.route_duration_seconds || 0),
          baseFarePaise: Number(row.base_fare_paise || 0),
          includedDistanceKm: Number(row.included_distance_km || 0),
          extraPerKmPaise: Number(row.extra_per_km_paise || 0),
          minimumFarePaise: Number(row.minimum_fare_paise || 0),
          extraDistanceMeters: Number(row.extra_distance_meters || 0),
          extraDistanceChargePaise: Number(row.extra_distance_charge_paise || 0),
          approvedAdditionalChargesPaise: Number(row.approved_additional_charges_paise || 0),
          additionalChargesDetail: Array.isArray(row.additional_charges_detail) ? row.additional_charges_detail : [],
          totalAmountPaise: Number(row.total_amount_paise || 0),
          commissionPercentSnapshot: Number(row.commission_percent_snapshot ?? 25),
          platformCommissionPaise: Number(row.platform_commission_paise || 0),
          driverSharePaise: Number(row.driver_share_paise || 0),
          currency: row.currency || 'INR',
          paymentMethod: row.payment_method,
          quoteStatus: row.quote_status,
          expiresAt: row.expires_at,
          acceptedAt: row.accepted_at || null,
          createdAt: row.created_at || null,
        };
      },
    },

    payments: {
      table: 'payments',
      fromRow(row) {
        return {
          id: row.id,
          bookingId: row.booking_id || null,
          quoteId: row.quote_id,
          customerId: row.customer_id,
          driverId: row.driver_id || null,
          paymentMethod: row.payment_method,
          amountPaise: Number(row.amount_paise || 0),
          currency: row.currency || 'INR',
          paymentStatus: row.payment_status,
          razorpayOrderId: row.razorpay_order_id || null,
          razorpayPaymentId: row.razorpay_payment_id || null,
          razorpaySignatureVerified: Boolean(row.razorpay_signature_verified),
          refundStatus: row.refund_status || 'none',
          refundReference: row.refund_reference || null,
          refundAmountPaise: Number(row.refund_amount_paise || 0),
          cashCollectedAt: row.cash_collected_at || null,
          cashReconciledAt: row.cash_reconciled_at || null,
          failureReason: row.failure_reason || null,
          createdAt: row.created_at || null,
          updatedAt: row.updated_at || null,
        };
      },
    },

    driverEarnings: {
      table: 'driver_earnings',
      fromRow(row) {
        return {
          id: row.id,
          bookingId: row.booking_id,
          quoteId: row.quote_id,
          driverId: row.driver_id,
          paymentMethod: row.payment_method,
          grossServiceAmountPaise: Number(row.gross_service_amount_paise || 0),
          commissionAmountPaise: Number(row.commission_amount_paise || 0),
          netDriverEarningPaise: Number(row.net_driver_earning_paise || 0),
          cashCollectedByDriverPaise: Number(row.cash_collected_by_driver_paise || 0),
          platformCommissionDuePaise: Number(row.platform_commission_due_paise || 0),
          earningStatus: row.earning_status,
          payoutStatus: row.payout_status,
          payoutReference: row.payout_reference || null,
          paidOutAt: row.paid_out_at || null,
          createdAt: row.created_at || null,
          updatedAt: row.updated_at || null,
        };
      },
    },
  };

  function formatInrFromPaise(paise) {
    const val = Number(paise || 0);
    if (!Number.isFinite(val)) return '₹0';
    const negative = val < 0;
    const absPaise = Math.round(Math.abs(val));
    const rupees = absPaise / 100;
    const hasFraction = absPaise % 100 !== 0;
    const formatted = rupees.toLocaleString('en-IN', {
      minimumFractionDigits: hasFraction ? 2 : 0,
      maximumFractionDigits: hasFraction ? 2 : 0,
    });
    return `${negative ? '-' : ''}₹${formatted}`;
  }

  function rupeesToPaise(rawValue) {
    const clean = String(rawValue ?? '').trim();
    if (!clean) return null;
    const num = Number(clean);
    if (!Number.isFinite(num) || num < 0) return null;
    return Math.round(num * 100);
  }

  function normalizeVehicleCategory(raw) {
    const s = String(raw || '').trim().toLowerCase();
    if (s === 'car' || s === 'sedan' || s === 'hatchback' || s === 'luxury / sports') return 'car';
    if (s === 'suv' || s === 'suv / crossover') return 'suv';
    if (s === 'commercial' || s === 'commercial vehicle' || s === 'pickup / van' || s === 'truck') return 'commercial';
    return null;
  }

  function vehicleCategoryLabel(cat) {
    const normalized = normalizeVehicleCategory(cat);
    if (normalized === 'suv') return 'SUV';
    if (normalized === 'commercial') return 'Commercial vehicle';
    if (normalized === 'car') return 'Car';
    return String(cat || '-');
  }

  function formatPaymentStatusLabel(status) {
    const map = {
      pending_cash: 'Cash Due on Service',
      cash_collected: 'Cash Collected',
      created: 'Payment Pending',
      authorized: 'Authorized',
      captured: 'Paid Online',
      failed: 'Payment Failed',
      refund_pending: 'Refund Pending',
      partially_refunded: 'Partially Refunded',
      refunded: 'Refunded',
      cancelled: 'Cancelled',
    };
    return map[status] || String(status || 'Pending');
  }

  window.CarTowingSupabaseAdapter = Object.freeze({
    mapping: SUPABASE_MAPPING,
    formatInrFromPaise,
    rupeesToPaise,
    normalizeVehicleCategory,
    vehicleCategoryLabel,
    formatPaymentStatusLabel,
    isLiveConfigured() {
      if (window.CarTowingLiveBackend && typeof window.CarTowingLiveBackend.isLiveEnabled === 'function') {
        return window.CarTowingLiveBackend.isLiveEnabled();
      }
      const cfg = window.CAR_TOWING_CONFIG;
      const url = String(cfg?.supabaseUrl || '').trim();
      const key = String(cfg?.supabaseAnonKey || '').trim();
      return Boolean(
        cfg &&
          cfg.mode === 'supabase' &&
          url &&
          !url.includes('YOUR_PROJECT_REF') &&
          key &&
          !key.includes('YOUR_SUPABASE_PUBLIC_ANON_KEY') &&
          !/^sb_secret_/i.test(key) &&
          !key.toLowerCase().includes('service_role'),
      );
    },
  });
})();
