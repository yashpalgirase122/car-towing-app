class UserProfile {
  const UserProfile({
    required this.id,
    required this.fullName,
    required this.phone,
    required this.email,
    required this.role,
    required this.accountStatus,
    this.createdAt,
  });

  final String id;
  final String fullName;
  final String phone;
  final String email;
  final String role;
  final String accountStatus;
  final DateTime? createdAt;

  bool get isActive => accountStatus == 'active';

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: (json['id'] ?? '').toString(),
      fullName: (json['full_name'] ?? 'User').toString(),
      phone: (json['phone'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      role: (json['role'] ?? 'customer').toString(),
      accountStatus: (json['account_status'] ?? 'active').toString(),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()),
    );
  }
}

class DriverProfile {
  const DriverProfile({
    required this.id,
    required this.userId,
    required this.city,
    required this.vehicleType,
    required this.vehicleNumber,
    required this.vehicleCapacity,
    required this.availabilityStatus,
    required this.verificationStatus,
    this.fullName,
    this.phone,
    this.email,
    this.accountStatus,
  });

  final String id;
  final String userId;
  final String city;
  final String vehicleType;
  final String vehicleNumber;
  final String vehicleCapacity;
  final String availabilityStatus;
  final String verificationStatus;
  final String? fullName;
  final String? phone;
  final String? email;
  final String? accountStatus;

  bool get isOnline => availabilityStatus == 'online';
  bool get isApproved => verificationStatus == 'approved';

  factory DriverProfile.fromJson(
    Map<String, dynamic> json, [
    UserProfile? owner,
  ]) {
    return DriverProfile(
      id: (json['id'] ?? '').toString(),
      userId: (json['user_id'] ?? '').toString(),
      city: (json['city'] ?? '').toString(),
      vehicleType: (json['vehicle_type'] ?? '').toString(),
      vehicleNumber: (json['vehicle_number'] ?? '').toString(),
      vehicleCapacity: (json['vehicle_capacity'] ?? '').toString(),
      availabilityStatus: (json['availability_status'] ?? 'offline').toString(),
      verificationStatus: (json['verification_status'] ?? 'pending').toString(),
      fullName: owner?.fullName,
      phone: owner?.phone,
      email: owner?.email,
      accountStatus: owner?.accountStatus,
    );
  }
}

class TowingServiceItem {
  const TowingServiceItem({
    required this.id,
    required this.serviceName,
    required this.description,
    required this.etaLabel,
    required this.isActive,
  });

  final String id;
  final String serviceName;
  final String description;
  final String etaLabel;
  final bool isActive;

  factory TowingServiceItem.fromJson(Map<String, dynamic> json) {
    return TowingServiceItem(
      id: (json['id'] ?? '').toString(),
      serviceName: (json['service_name'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      etaLabel: (json['eta_label'] ?? '15-20 min').toString(),
      isActive: json['is_active'] == true,
    );
  }
}

class AdditionalChargeOption {
  const AdditionalChargeOption({
    required this.code,
    required this.label,
    required this.amountPaise,
  });

  final String code;
  final String label;
  final int amountPaise;

  Map<String, dynamic> toJson() => {
        'code': code,
        'label': label,
        'amount_paise': amountPaise,
      };

  static List<AdditionalChargeOption> parseList(dynamic raw) {
    if (raw is! List) return const [];
    final out = <AdditionalChargeOption>[];
    for (final item in raw) {
      if (item is Map) {
        final m = Map<String, dynamic>.from(item);
        final code = (m['code'] ?? '').toString().trim();
        final label = (m['label'] ?? code).toString().trim();
        final amt = (m['amount_paise'] as num?)?.round() ?? 0;
        if (code.isNotEmpty && amt >= 0) {
          out.add(AdditionalChargeOption(
            code: code,
            label: label,
            amountPaise: amt,
          ));
        }
      }
    }
    return out;
  }
}

class PlatformSettingsConfig {
  const PlatformSettingsConfig({
    required this.commissionPercent,
    required this.cashEnabled,
    required this.razorpayEnabled,
    required this.razorpayRouteEnabled,
    required this.routeTransferOnEvent,
    required this.currency,
    required this.quoteTtlMinutes,
    this.auditNote,
    this.updatedAt,
  });

  final int commissionPercent;
  final bool cashEnabled;
  final bool razorpayEnabled;
  final bool razorpayRouteEnabled;
  final String routeTransferOnEvent;
  final String currency;
  final int quoteTtlMinutes;
  final String? auditNote;
  final DateTime? updatedAt;

  factory PlatformSettingsConfig.defaults() => const PlatformSettingsConfig(
        commissionPercent: 25,
        cashEnabled: true,
        razorpayEnabled: false,
        razorpayRouteEnabled: false,
        routeTransferOnEvent: 'booking_completed',
        currency: 'INR',
        quoteTtlMinutes: 15,
      );

  factory PlatformSettingsConfig.fromJson(Map<String, dynamic> json) {
    return PlatformSettingsConfig(
      commissionPercent: (json['commission_percent'] as num?)?.round() ?? 25,
      cashEnabled: json['cash_enabled'] != false,
      razorpayEnabled: json['razorpay_enabled'] == true,
      razorpayRouteEnabled: json['razorpay_route_enabled'] == true,
      routeTransferOnEvent:
          (json['route_transfer_on_event'] ?? 'booking_completed').toString(),
      currency: (json['currency'] ?? 'INR').toString(),
      quoteTtlMinutes: (json['quote_ttl_minutes'] as num?)?.round() ?? 15,
      auditNote: json['audit_note']?.toString(),
      updatedAt: DateTime.tryParse((json['updated_at'] ?? '').toString()),
    );
  }
}

class ServicePricingItem {
  const ServicePricingItem({
    required this.id,
    required this.serviceId,
    required this.vehicleCategory,
    required this.baseFarePaise,
    required this.includedDistanceKm,
    required this.extraPerKmPaise,
    required this.minimumFarePaise,
    required this.waitingFreeMinutes,
    required this.waitingChargePerMinPaise,
    required this.permittedAdditionalCharges,
    required this.isActive,
    required this.versionNumber,
  });

  final String id;
  final String serviceId;
  final String vehicleCategory;
  final int baseFarePaise;
  final int includedDistanceKm;
  final int extraPerKmPaise;
  final int minimumFarePaise;
  final int waitingFreeMinutes;
  final int waitingChargePerMinPaise;
  final List<AdditionalChargeOption> permittedAdditionalCharges;
  final bool isActive;
  final int versionNumber;

  String get categoryLabel {
    switch (vehicleCategory) {
      case 'two_wheeler':
        return 'Two Wheeler';
      case 'three_wheeler':
        return 'Three Wheeler';
      case 'hatchback':
        return 'Hatchback';
      case 'sedan':
        return 'Sedan';
      case 'suv':
        return 'SUV';
      case 'commercial':
        return 'Commercial vehicle';
      case 'fixed':
        return 'Fixed Price';
      default:
        return 'Car';
    }
  }

  static String normalizeVehicleCategory(String vehicleType) {
    switch (vehicleType.trim().toLowerCase()) {
      case 'two wheeler':
      case 'two_wheeler':
        return 'two_wheeler';
      case 'three wheeler':
      case 'three_wheeler':
        return 'three_wheeler';
      case 'hatchback':
        return 'hatchback';
      case 'sedan':
        return 'sedan';
      case 'suv':
      case 'suv / crossover':
        return 'suv';
      case 'commercial vehicle':
      case 'commercial':
      case 'pickup / van':
        return 'commercial';
      case 'fixed':
        return 'fixed';
      default:
        return 'car';
    }
  }

  static ServicePricingItem? findActivePriceForSelection(
    List<ServicePricingItem> pricing, {
    required String serviceId,
    required String serviceName,
    required String vehicleType,
  }) {
    final activeForService =
        pricing.where((p) => p.serviceId == serviceId && p.isActive).toList();
    if (activeForService.isEmpty) return null;
    final cat = normalizeVehicleCategory(vehicleType);
    final isTowing = serviceName.toLowerCase().contains('towing');

    final exact = activeForService
        .where((p) => p.vehicleCategory == cat)
        .firstOrNull;
    if (exact != null) return exact;
    if (isTowing) {
      // Fallback for legacy towing configurations using 'car'
      if (cat == 'sedan' || cat == 'hatchback') {
        return activeForService
            .where((p) => p.vehicleCategory == 'car')
            .firstOrNull;
      }
      return null;
    }
    return activeForService
            .where((p) => p.vehicleCategory == 'fixed')
            .firstOrNull ??
        activeForService.where((p) => p.vehicleCategory == 'car').firstOrNull ??
        activeForService.first;
  }

  static String formatInr(int paise) {
    final rupees = paise / 100.0;
    if (paise % 100 == 0) {
      return '₹${rupees.toStringAsFixed(0)}';
    }
    return '₹${rupees.toStringAsFixed(2)}';
  }

  factory ServicePricingItem.fromJson(Map<String, dynamic> json) {
    return ServicePricingItem(
      id: (json['id'] ?? '').toString(),
      serviceId: (json['service_id'] ?? '').toString(),
      vehicleCategory: (json['vehicle_category'] ?? 'car').toString(),
      baseFarePaise: (json['base_fare_paise'] as num?)?.round() ?? 0,
      includedDistanceKm: (json['included_distance_km'] as num?)?.round() ?? 5,
      extraPerKmPaise: (json['extra_per_km_paise'] as num?)?.round() ?? 0,
      minimumFarePaise: (json['minimum_fare_paise'] as num?)?.round() ?? 0,
      waitingFreeMinutes: (json['waiting_free_minutes'] as num?)?.round() ?? 15,
      waitingChargePerMinPaise:
          (json['waiting_charge_per_min_paise'] as num?)?.round() ?? 0,
      permittedAdditionalCharges:
          AdditionalChargeOption.parseList(json['permitted_additional_charges']),
      isActive: json['is_active'] == true,
      versionNumber: (json['version_number'] as num?)?.round() ?? 1,
    );
  }
}

class BookingPriceQuote {
  const BookingPriceQuote({
    required this.id,
    this.bookingId,
    required this.serviceNameSnapshot,
    required this.vehicleCategory,
    required this.routeDistanceMeters,
    required this.routeDurationSeconds,
    required this.baseFarePaise,
    required this.includedDistanceKm,
    required this.extraPerKmPaise,
    required this.minimumFarePaise,
    required this.extraDistanceMeters,
    required this.extraDistanceChargePaise,
    required this.approvedAdditionalChargesPaise,
    required this.additionalChargesDetail,
    required this.totalAmountPaise,
    required this.commissionPercentSnapshot,
    required this.platformCommissionPaise,
    required this.driverSharePaise,
    required this.paymentMethod,
    required this.quoteStatus,
    this.expiresAt,
  });

  final String id;
  final String? bookingId;
  final String serviceNameSnapshot;
  final String vehicleCategory;
  final int routeDistanceMeters;
  final int routeDurationSeconds;
  final int baseFarePaise;
  final int includedDistanceKm;
  final int extraPerKmPaise;
  final int minimumFarePaise;
  final int extraDistanceMeters;
  final int extraDistanceChargePaise;
  final int approvedAdditionalChargesPaise;
  final List<AdditionalChargeOption> additionalChargesDetail;
  final int totalAmountPaise;
  final int commissionPercentSnapshot;
  final int platformCommissionPaise;
  final int driverSharePaise;
  final String paymentMethod;
  final String quoteStatus;
  final DateTime? expiresAt;

  String get distanceKmLabel =>
      '${(routeDistanceMeters / 1000.0).toStringAsFixed(1)} km';

  bool get minimumFareApplied =>
      (baseFarePaise + extraDistanceChargePaise) < minimumFarePaise;

  factory BookingPriceQuote.fromJson(Map<String, dynamic> json) {
    return BookingPriceQuote(
      id: (json['id'] ?? '').toString(),
      bookingId: json['booking_id']?.toString(),
      serviceNameSnapshot: (json['service_name_snapshot'] ?? '').toString(),
      vehicleCategory: (json['vehicle_category'] ?? 'car').toString(),
      routeDistanceMeters: (json['route_distance_meters'] as num?)?.round() ?? 0,
      routeDurationSeconds:
          (json['route_duration_seconds'] as num?)?.round() ?? 0,
      baseFarePaise: (json['base_fare_paise'] as num?)?.round() ?? 0,
      includedDistanceKm: (json['included_distance_km'] as num?)?.round() ?? 5,
      extraPerKmPaise: (json['extra_per_km_paise'] as num?)?.round() ?? 0,
      minimumFarePaise: (json['minimum_fare_paise'] as num?)?.round() ?? 0,
      extraDistanceMeters: (json['extra_distance_meters'] as num?)?.round() ?? 0,
      extraDistanceChargePaise:
          (json['extra_distance_charge_paise'] as num?)?.round() ?? 0,
      approvedAdditionalChargesPaise:
          (json['approved_additional_charges_paise'] as num?)?.round() ?? 0,
      additionalChargesDetail:
          AdditionalChargeOption.parseList(json['additional_charges_detail']),
      totalAmountPaise: (json['total_amount_paise'] as num?)?.round() ?? 0,
      commissionPercentSnapshot:
          (json['commission_percent_snapshot'] as num?)?.round() ?? 25,
      platformCommissionPaise:
          (json['platform_commission_paise'] as num?)?.round() ?? 0,
      driverSharePaise: (json['driver_share_paise'] as num?)?.round() ?? 0,
      paymentMethod: (json['payment_method'] ?? 'cash').toString(),
      quoteStatus: (json['quote_status'] ?? 'pending_acceptance').toString(),
      expiresAt: DateTime.tryParse((json['expires_at'] ?? '').toString()),
    );
  }
}

class PaymentRecord {
  const PaymentRecord({
    required this.id,
    this.bookingId,
    required this.paymentMethod,
    required this.amountPaise,
    required this.paymentStatus,
    required this.refundStatus,
    this.razorpayOrderId,
    this.razorpayPaymentId,
    this.razorpayPaymentMethod,
    this.gatewayFeePaise = 0,
    this.gatewayTaxPaise = 0,
    this.netGatewaySettlementPaise,
    this.refundAmountPaise = 0,
    this.refundReference,
    this.transferReversalStatus = 'none',
    this.failureReason,
    this.cashCollectedAt,
    this.cashReconciledAt,
    this.createdAt,
  });

  final String id;
  final String? bookingId;
  final String paymentMethod;
  final int amountPaise;
  final String paymentStatus;
  final String refundStatus;
  final String? razorpayOrderId;
  final String? razorpayPaymentId;
  final String? razorpayPaymentMethod;
  final int gatewayFeePaise;
  final int gatewayTaxPaise;
  final int? netGatewaySettlementPaise;
  final int refundAmountPaise;
  final String? refundReference;
  final String transferReversalStatus;
  final String? failureReason;
  final DateTime? cashCollectedAt;
  final DateTime? cashReconciledAt;
  final DateTime? createdAt;

  factory PaymentRecord.fromJson(Map<String, dynamic> json) {
    return PaymentRecord(
      id: (json['id'] ?? '').toString(),
      bookingId: json['booking_id']?.toString(),
      paymentMethod: (json['payment_method'] ?? 'cash').toString(),
      amountPaise: (json['amount_paise'] as num?)?.round() ?? 0,
      paymentStatus: (json['payment_status'] ?? 'pending_cash').toString(),
      refundStatus: (json['refund_status'] ?? 'none').toString(),
      razorpayOrderId: json['razorpay_order_id']?.toString(),
      razorpayPaymentId: json['razorpay_payment_id']?.toString(),
      razorpayPaymentMethod: json['razorpay_payment_method']?.toString(),
      gatewayFeePaise: (json['gateway_fee_paise'] as num?)?.round() ?? 0,
      gatewayTaxPaise: (json['gateway_tax_paise'] as num?)?.round() ?? 0,
      netGatewaySettlementPaise:
          (json['net_gateway_settlement_paise'] as num?)?.round(),
      refundAmountPaise: (json['refund_amount_paise'] as num?)?.round() ?? 0,
      refundReference: json['refund_reference']?.toString(),
      transferReversalStatus:
          (json['transfer_reversal_status'] ?? 'none').toString(),
      failureReason: json['failure_reason']?.toString(),
      cashCollectedAt:
          DateTime.tryParse((json['cash_collected_at'] ?? '').toString()),
      cashReconciledAt:
          DateTime.tryParse((json['cash_reconciled_at'] ?? '').toString()),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()),
    );
  }
}

class DriverEarningRecord {
  const DriverEarningRecord({
    required this.id,
    required this.bookingId,
    required this.driverId,
    required this.paymentMethod,
    required this.grossServiceAmountPaise,
    required this.commissionAmountPaise,
    required this.netDriverEarningPaise,
    required this.cashCollectedByDriverPaise,
    required this.platformCommissionDuePaise,
    required this.earningStatus,
    required this.payoutStatus,
    this.payoutReference,
    this.paidOutAt,
    this.createdAt,
  });

  final String id;
  final String bookingId;
  final String driverId;
  final String paymentMethod;
  final int grossServiceAmountPaise;
  final int commissionAmountPaise;
  final int netDriverEarningPaise;
  final int cashCollectedByDriverPaise;
  final int platformCommissionDuePaise;
  final String earningStatus;
  final String payoutStatus;
  final String? payoutReference;
  final DateTime? paidOutAt;
  final DateTime? createdAt;

  factory DriverEarningRecord.fromJson(Map<String, dynamic> json) {
    return DriverEarningRecord(
      id: (json['id'] ?? '').toString(),
      bookingId: (json['booking_id'] ?? '').toString(),
      driverId: (json['driver_id'] ?? '').toString(),
      paymentMethod: (json['payment_method'] ?? 'cash').toString(),
      grossServiceAmountPaise:
          (json['gross_service_amount_paise'] as num?)?.round() ?? 0,
      commissionAmountPaise:
          (json['commission_amount_paise'] as num?)?.round() ?? 0,
      netDriverEarningPaise:
          (json['net_driver_earning_paise'] as num?)?.round() ?? 0,
      cashCollectedByDriverPaise:
          (json['cash_collected_by_driver_paise'] as num?)?.round() ?? 0,
      platformCommissionDuePaise:
          (json['platform_commission_due_paise'] as num?)?.round() ?? 0,
      earningStatus: (json['earning_status'] ?? '').toString(),
      payoutStatus: (json['payout_status'] ?? 'pending').toString(),
      payoutReference: json['payout_reference']?.toString(),
      paidOutAt: DateTime.tryParse((json['paid_out_at'] ?? '').toString()),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()),
    );
  }
}

class DriverKycVerification {
  const DriverKycVerification({
    required this.id,
    required this.driverId,
    required this.provider,
    required this.verificationStatus,
    required this.consentAccepted,
    this.kycReferenceId,
    this.failureReason,
    this.verifiedAt,
  });

  final String id;
  final String driverId;
  final String provider;
  final String verificationStatus; // 'not_started' | 'pending' | 'verified' | 'failed'
  final bool consentAccepted;
  final String? kycReferenceId;
  final String? failureReason;
  final DateTime? verifiedAt;

  factory DriverKycVerification.fromJson(Map<String, dynamic> json) {
    return DriverKycVerification(
      id: (json['id'] ?? '').toString(),
      driverId: (json['driver_id'] ?? '').toString(),
      provider: (json['provider'] ?? 'authorized_aadhaar_kyc').toString(),
      verificationStatus: (json['verification_status'] ?? 'not_started').toString(),
      consentAccepted: json['consent_accepted'] == true,
      kycReferenceId: json['kyc_reference_id']?.toString(),
      failureReason: json['failure_reason']?.toString(),
      verifiedAt: DateTime.tryParse((json['verified_at'] ?? '').toString()),
    );
  }
}

class DriverPayoutAccount {
  const DriverPayoutAccount({
    required this.id,
    required this.driverId,
    required this.accountHolderName,
    required this.bankAccountLast4,
    required this.ifscCode,
    required this.kycStatus,
    required this.payoutsEnabled,
    this.bankVerificationStatus = 'not_submitted',
    this.upiId,
    this.upiVerificationStatus = 'not_submitted',
    this.upiSupportedForRoute = false,
    this.preferredPayoutMethod = 'bank_account',
    this.bankName,
    this.razorpayLinkedAccountId,
    this.lastSyncError,
  });

  final String id;
  final String driverId;
  final String accountHolderName;
  final String? bankName;
  final String bankAccountLast4;
  final String ifscCode;
  final String kycStatus;
  final bool payoutsEnabled;
  final String bankVerificationStatus;
  final String? upiId;
  final String upiVerificationStatus;
  final bool upiSupportedForRoute;
  final String preferredPayoutMethod;
  final String? razorpayLinkedAccountId;
  final String? lastSyncError;

  factory DriverPayoutAccount.fromJson(Map<String, dynamic> json) {
    return DriverPayoutAccount(
      id: (json['id'] ?? '').toString(),
      driverId: (json['driver_id'] ?? '').toString(),
      accountHolderName: (json['account_holder_name'] ?? '').toString(),
      bankName: json['bank_name']?.toString(),
      bankAccountLast4: (json['bank_account_last4'] ?? '****').toString(),
      ifscCode: (json['ifsc_code'] ?? '').toString(),
      kycStatus: (json['kyc_status'] ?? 'not_submitted').toString(),
      payoutsEnabled: json['payouts_enabled'] == true,
      bankVerificationStatus:
          (json['bank_verification_status'] ?? 'not_submitted').toString(),
      upiId: json['upi_id']?.toString(),
      upiVerificationStatus:
          (json['upi_verification_status'] ?? 'not_submitted').toString(),
      upiSupportedForRoute: json['upi_supported_for_route'] == true,
      preferredPayoutMethod:
          (json['preferred_payout_method'] ?? 'bank_account').toString(),
      razorpayLinkedAccountId: json['razorpay_linked_account_id']?.toString(),
      lastSyncError: json['last_sync_error']?.toString(),
    );
  }
}

class PlatformSettlementRecord {
  const PlatformSettlementRecord({
    required this.id,
    required this.razorpaySettlementId,
    required this.amountPaise,
    required this.feesPaise,
    required this.taxPaise,
    required this.settlementStatus,
    this.utr,
    this.settledAt,
  });

  final String id;
  final String razorpaySettlementId;
  final int amountPaise;
  final int feesPaise;
  final int taxPaise;
  final String settlementStatus;
  final String? utr;
  final DateTime? settledAt;

  factory PlatformSettlementRecord.fromJson(Map<String, dynamic> json) {
    return PlatformSettlementRecord(
      id: (json['id'] ?? '').toString(),
      razorpaySettlementId:
          (json['razorpay_settlement_id'] ?? '').toString(),
      amountPaise: (json['amount_paise'] as num?)?.round() ?? 0,
      feesPaise: (json['fees_paise'] as num?)?.round() ?? 0,
      taxPaise: (json['tax_paise'] as num?)?.round() ?? 0,
      settlementStatus: (json['settlement_status'] ?? 'created').toString(),
      utr: json['utr']?.toString(),
      settledAt: DateTime.tryParse((json['settled_at'] ?? '').toString()),
    );
  }
}

class RazorpayTransferRecord {
  const RazorpayTransferRecord({
    required this.id,
    required this.bookingId,
    required this.paymentId,
    required this.driverId,
    required this.razorpayPaymentId,
    required this.razorpayLinkedAccountId,
    required this.grossAmountPaise,
    required this.platformCommissionPaise,
    required this.transferAmountPaise,
    required this.transferStatus,
    required this.settlementStatus,
    this.razorpayTransferId,
    this.razorpaySettlementId,
    this.failureReason,
    this.reversedAmountPaise = 0,
    this.createdAt,
  });

  final String id;
  final String bookingId;
  final String paymentId;
  final String driverId;
  final String razorpayPaymentId;
  final String razorpayLinkedAccountId;
  final String? razorpayTransferId;
  final int grossAmountPaise;
  final int platformCommissionPaise;
  final int transferAmountPaise;
  final String transferStatus;
  final String settlementStatus;
  final String? razorpaySettlementId;
  final String? failureReason;
  final int reversedAmountPaise;
  final DateTime? createdAt;

  factory RazorpayTransferRecord.fromJson(Map<String, dynamic> json) {
    return RazorpayTransferRecord(
      id: (json['id'] ?? '').toString(),
      bookingId: (json['booking_id'] ?? '').toString(),
      paymentId: (json['payment_id'] ?? '').toString(),
      driverId: (json['driver_id'] ?? '').toString(),
      razorpayPaymentId: (json['razorpay_payment_id'] ?? '').toString(),
      razorpayLinkedAccountId:
          (json['razorpay_linked_account_id'] ?? '').toString(),
      razorpayTransferId: json['razorpay_transfer_id']?.toString(),
      grossAmountPaise: (json['gross_amount_paise'] as num?)?.round() ?? 0,
      platformCommissionPaise:
          (json['platform_commission_paise'] as num?)?.round() ?? 0,
      transferAmountPaise:
          (json['transfer_amount_paise'] as num?)?.round() ?? 0,
      transferStatus: (json['transfer_status'] ?? 'pending').toString(),
      settlementStatus: (json['settlement_status'] ?? 'pending').toString(),
      razorpaySettlementId: json['razorpay_settlement_id']?.toString(),
      failureReason: json['failure_reason']?.toString(),
      reversedAmountPaise: (json['reversed_amount_paise'] as num?)?.round() ?? 0,
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()),
    );
  }
}

class DriverDailySettlement {
  const DriverDailySettlement({
    required this.id,
    required this.settlementDate,
    required this.driverId,
    required this.totalCompletedBookings,
    required this.totalCollectedFarePaise,
    required this.platformCommissionPaise,
    required this.driverSharePaise,
    required this.transferredPaise,
    required this.pendingSettlementPaise,
    required this.failedTransferPaise,
    required this.reversedPaise,
    required this.settlementStatus,
    this.payoutReference,
    this.bankSettledAt,
  });

  final String id;
  final String settlementDate;
  final String driverId;
  final int totalCompletedBookings;
  final int totalCollectedFarePaise;
  final int platformCommissionPaise;
  final int driverSharePaise;
  final int transferredPaise;
  final int pendingSettlementPaise;
  final int failedTransferPaise;
  final int reversedPaise;
  final String settlementStatus;
  final String? payoutReference;
  final DateTime? bankSettledAt;

  factory DriverDailySettlement.fromJson(Map<String, dynamic> json) {
    return DriverDailySettlement(
      id: (json['id'] ?? '').toString(),
      settlementDate: (json['settlement_date'] ?? '').toString(),
      driverId: (json['driver_id'] ?? '').toString(),
      totalCompletedBookings:
          (json['total_completed_bookings'] as num?)?.round() ?? 0,
      totalCollectedFarePaise:
          (json['total_collected_fare_paise'] as num?)?.round() ?? 0,
      platformCommissionPaise:
          (json['platform_commission_paise'] as num?)?.round() ?? 0,
      driverSharePaise: (json['driver_share_paise'] as num?)?.round() ?? 0,
      transferredPaise: (json['transferred_paise'] as num?)?.round() ?? 0,
      pendingSettlementPaise:
          (json['pending_settlement_paise'] as num?)?.round() ?? 0,
      failedTransferPaise: (json['failed_transfer_paise'] as num?)?.round() ?? 0,
      reversedPaise: (json['reversed_paise'] as num?)?.round() ?? 0,
      settlementStatus: (json['settlement_status'] ?? 'Pending').toString(),
      payoutReference: json['payout_reference']?.toString(),
      bankSettledAt:
          DateTime.tryParse((json['bank_settled_at'] ?? '').toString()),
    );
  }
}

class BookingStatusEvent {
  const BookingStatusEvent({
    this.previousStatus,
    required this.newStatus,
    this.changedByRole,
    this.note,
    this.changedAt,
  });

  final String? previousStatus;
  final String newStatus;
  final String? changedByRole;
  final String? note;
  final DateTime? changedAt;

  factory BookingStatusEvent.fromJson(Map<String, dynamic> json) {
    return BookingStatusEvent(
      previousStatus: json['previous_status']?.toString(),
      newStatus: (json['new_status'] ?? '').toString(),
      changedByRole: json['changed_by_role']?.toString(),
      note: json['note']?.toString(),
      changedAt: DateTime.tryParse((json['changed_at'] ?? '').toString()),
    );
  }
}

class PaymentCapabilities {
  const PaymentCapabilities({
    required this.cashAvailable,
    required this.onlineAvailable,
    required this.routeAvailable,
    required this.supportedOnlineMethods,
    required this.onlineUnavailableReason,
    required this.pricingEdgeAvailable,
    this.commissionPercent = 25,
  });

  final bool cashAvailable;
  final bool onlineAvailable;
  final bool routeAvailable;
  final List<String> supportedOnlineMethods;
  final String onlineUnavailableReason;
  final bool pricingEdgeAvailable;
  final int commissionPercent;
}

class BookingRecord {
  const BookingRecord({
    required this.id,
    required this.bookingCode,
    required this.customerId,
    required this.service,
    required this.pickupLocation,
    required this.dropLocation,
    required this.vehicleType,
    required this.carModel,
    required this.status,
    this.driverId,
    this.serviceId,
    this.estimatedDistance,
    this.createdAt,
    this.customerName,
    this.customerPhone,
    this.driverName,
    this.driverVehicle,
    this.servicePricePaise,
    this.totalBillPaise,
    this.paymentMethod,
    this.paymentStatus,
    this.billSnapshot,
    this.quote,
    this.payment,
    this.history = const [],
  });

  final String id;
  final String bookingCode;
  final String customerId;
  final String? driverId;
  final String? serviceId;
  final String service;
  final String pickupLocation;
  final String dropLocation;
  final String vehicleType;
  final String carModel;
  final String? estimatedDistance;
  final String status;
  final DateTime? createdAt;
  final String? customerName;
  final String? customerPhone;
  final String? driverName;
  final String? driverVehicle;
  final int? servicePricePaise;
  final int? totalBillPaise;
  final String? paymentMethod; // 'CASH' | 'ONLINE'
  final String? paymentStatus; // 'NOT_PAID' | 'PAYMENT_PENDING' | 'PAID' | 'FAILED'
  final Map<String, dynamic>? billSnapshot;
  final BookingPriceQuote? quote;
  final PaymentRecord? payment;
  final List<BookingStatusEvent> history;

  String get displayCode =>
      bookingCode.startsWith('#') ? bookingCode : '#$bookingCode';

  int? get displayServicePricePaise =>
      servicePricePaise ?? quote?.baseFarePaise;

  int? get displayBillTotalPaise => totalBillPaise ?? quote?.totalAmountPaise;

  String? get displayPaymentMethod {
    if (paymentMethod != null && paymentMethod!.trim().isNotEmpty) {
      return paymentMethod!.trim().toUpperCase();
    }
    if (payment != null) {
      return payment!.paymentMethod == 'razorpay' ? 'ONLINE' : 'CASH';
    }
    if (quote != null) {
      return quote!.paymentMethod == 'razorpay' ? 'ONLINE' : 'CASH';
    }
    return null;
  }

  String get rawPaymentStatus {
    if (paymentStatus != null && paymentStatus!.trim().isNotEmpty) {
      return paymentStatus!.trim();
    }
    if (payment != null) return payment!.paymentStatus;
    if (displayPaymentMethod == 'CASH') return 'NOT_PAID';
    if (displayPaymentMethod == 'ONLINE') return 'PAYMENT_PENDING';
    return 'NOT_PAID';
  }

  /// Simplified Driver & Customer bill payment status label:
  /// Pending | Paid | Failed
  String get displayPaymentStatusLabel {
    final s = rawPaymentStatus.toUpperCase();
    if (s == 'PAID' || s == 'CAPTURED' || s == 'CASH_COLLECTED') return 'Paid';
    if (s == 'FAILED') return 'Failed';
    return 'Pending';
  }

  factory BookingRecord.fromJson(
    Map<String, dynamic> json, {
    String? customerName,
    String? customerPhone,
    String? driverName,
    String? driverVehicle,
    BookingPriceQuote? quote,
    PaymentRecord? payment,
    List<BookingStatusEvent> history = const [],
  }) {
    final rawSnap = json['bill_snapshot'];
    return BookingRecord(
      id: (json['id'] ?? '').toString(),
      bookingCode: (json['booking_code'] ?? json['id'] ?? '').toString(),
      customerId: (json['customer_id'] ?? '').toString(),
      driverId: json['driver_id']?.toString(),
      serviceId: json['service_id']?.toString(),
      service: (json['service'] ?? '').toString(),
      pickupLocation: (json['pickup_location'] ?? '').toString(),
      dropLocation: (json['drop_location'] ?? '').toString(),
      vehicleType: (json['vehicle_type'] ?? '').toString(),
      carModel: (json['car_model'] ?? '').toString(),
      estimatedDistance: json['estimated_distance']?.toString(),
      status: (json['status'] ?? 'Pending').toString(),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()),
      customerName: customerName,
      customerPhone: customerPhone,
      driverName: driverName,
      driverVehicle: driverVehicle,
      servicePricePaise: (json['service_price_paise'] as num?)?.round(),
      totalBillPaise: (json['total_bill_paise'] as num?)?.round(),
      paymentMethod: json['payment_method']?.toString(),
      paymentStatus: json['payment_status']?.toString(),
      billSnapshot: rawSnap is Map ? Map<String, dynamic>.from(rawSnap) : null,
      quote: quote,
      payment: payment,
      history: history,
    );
  }
}

class SessionContext {
  const SessionContext({
    required this.profile,
    this.driver,
  });

  final UserProfile profile;
  final DriverProfile? driver;
}
