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

class PlatformSettingsConfig {
  const PlatformSettingsConfig({
    required this.commissionPercent,
    required this.cashEnabled,
    required this.razorpayEnabled,
    required this.currency,
    required this.quoteTtlMinutes,
    this.auditNote,
    this.updatedAt,
  });

  final int commissionPercent;
  final bool cashEnabled;
  final bool razorpayEnabled;
  final String currency;
  final int quoteTtlMinutes;
  final String? auditNote;
  final DateTime? updatedAt;

  factory PlatformSettingsConfig.defaults() => const PlatformSettingsConfig(
        commissionPercent: 25,
        cashEnabled: true,
        razorpayEnabled: false,
        currency: 'INR',
        quoteTtlMinutes: 15,
      );

  factory PlatformSettingsConfig.fromJson(Map<String, dynamic> json) {
    return PlatformSettingsConfig(
      commissionPercent: (json['commission_percent'] as num?)?.round() ?? 25,
      cashEnabled: json['cash_enabled'] != false,
      razorpayEnabled: json['razorpay_enabled'] == true,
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
  final bool isActive;
  final int versionNumber;

  String get categoryLabel {
    switch (vehicleCategory) {
      case 'suv':
        return 'SUV';
      case 'commercial':
        return 'Commercial vehicle';
      default:
        return 'Car';
    }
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
    required this.extraDistanceMeters,
    required this.extraDistanceChargePaise,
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
  final int extraDistanceMeters;
  final int extraDistanceChargePaise;
  final int totalAmountPaise;
  final int commissionPercentSnapshot;
  final int platformCommissionPaise;
  final int driverSharePaise;
  final String paymentMethod;
  final String quoteStatus;
  final DateTime? expiresAt;

  String get distanceKmLabel => '${(routeDistanceMeters / 1000.0).toStringAsFixed(1)} km';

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
      extraDistanceMeters: (json['extra_distance_meters'] as num?)?.round() ?? 0,
      extraDistanceChargePaise:
          (json['extra_distance_charge_paise'] as num?)?.round() ?? 0,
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
    this.cashCollectedAt,
    this.cashReconciledAt,
  });

  final String id;
  final String? bookingId;
  final String paymentMethod;
  final int amountPaise;
  final String paymentStatus;
  final String refundStatus;
  final DateTime? cashCollectedAt;
  final DateTime? cashReconciledAt;

  factory PaymentRecord.fromJson(Map<String, dynamic> json) {
    return PaymentRecord(
      id: (json['id'] ?? '').toString(),
      bookingId: json['booking_id']?.toString(),
      paymentMethod: (json['payment_method'] ?? 'cash').toString(),
      amountPaise: (json['amount_paise'] as num?)?.round() ?? 0,
      paymentStatus: (json['payment_status'] ?? 'pending_cash').toString(),
      refundStatus: (json['refund_status'] ?? 'none').toString(),
      cashCollectedAt:
          DateTime.tryParse((json['cash_collected_at'] ?? '').toString()),
      cashReconciledAt:
          DateTime.tryParse((json['cash_reconciled_at'] ?? '').toString()),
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
    required this.onlineUnavailableReason,
    required this.pricingEdgeAvailable,
  });

  final bool cashAvailable;
  final bool onlineAvailable;
  final String onlineUnavailableReason;
  final bool pricingEdgeAvailable;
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
  final BookingPriceQuote? quote;
  final PaymentRecord? payment;
  final List<BookingStatusEvent> history;

  String get displayCode =>
      bookingCode.startsWith('#') ? bookingCode : '#$bookingCode';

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
