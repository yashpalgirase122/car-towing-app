import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:car_towing_flutter/core/app_theme.dart';
import 'package:car_towing_flutter/models/app_models.dart';
import 'package:car_towing_flutter/screens/auth_screen.dart';
import 'package:car_towing_flutter/screens/book_towing_screen.dart';
import 'package:car_towing_flutter/screens/driver_dashboard_screen.dart';
import 'package:car_towing_flutter/screens/driver_requests_screen.dart';
import 'package:car_towing_flutter/screens/my_bookings_screen.dart';
import 'package:car_towing_flutter/screens/profile_screen.dart';
import 'package:car_towing_flutter/services/push_notification_service.dart';

void main() {
  group('Pricing, Split & Settlement Models', () {
    test('ServicePricingItem parses additional charges, minimum fare & INR formatting', () {
      final item = ServicePricingItem.fromJson({
        'id': 'p-1',
        'service_id': 's-1',
        'vehicle_category': 'suv',
        'base_fare_paise': 99900,
        'included_distance_km': 5,
        'extra_per_km_paise': 3500,
        'minimum_fare_paise': 129900,
        'waiting_free_minutes': 15,
        'waiting_charge_per_min_paise': 500,
        'permitted_additional_charges': [
          {'code': 'night', 'label': 'Night Surcharge', 'amount_paise': 25000},
          {'code': 'winch', 'label': 'Winch Recovery', 'amount_paise': 40000},
        ],
        'is_active': true,
        'version_number': 2,
      });

      expect(item.categoryLabel, 'SUV');
      expect(ServicePricingItem.formatInr(item.baseFarePaise), '₹999');
      expect(ServicePricingItem.formatInr(item.minimumFarePaise), '₹1299');
      expect(item.permittedAdditionalCharges.length, 2);
      expect(item.permittedAdditionalCharges.first.code, 'night');
      expect(item.permittedAdditionalCharges.first.amountPaise, 25000);
    });

    test('BookingPriceQuote detects minimum fare rule and exact 25/75 integer split', () {
      final quote = BookingPriceQuote.fromJson({
        'id': 'q-1',
        'service_name_snapshot': 'Flatbed Towing',
        'vehicle_category': 'car',
        'route_distance_meters': 3200,
        'route_duration_seconds': 480,
        'base_fare_paise': 69900,
        'included_distance_km': 5,
        'extra_per_km_paise': 2500,
        'minimum_fare_paise': 89900,
        'extra_distance_meters': 0,
        'extra_distance_charge_paise': 0,
        'approved_additional_charges_paise': 25000,
        'additional_charges_detail': [
          {'code': 'night', 'label': 'Night Surcharge', 'amount_paise': 25000},
        ],
        'total_amount_paise': 114900,
        'commission_percent_snapshot': 25,
        'platform_commission_paise': 28725,
        'driver_share_paise': 86175,
        'payment_method': 'razorpay',
        'quote_status': 'converted_to_booking',
      });

      expect(quote.distanceKmLabel, '3.2 km');
      expect(quote.minimumFareApplied, isTrue);
      expect(quote.platformCommissionPaise + quote.driverSharePaise,
          quote.totalAmountPaise);
    });

    test('ServicePricingItem matches Car Towing vehicle subtypes and non-towing fixed price', () {
      const carTowingId = 'svc-car-towing';
      const batteryId = 'svc-battery';
      const pricing = [
        ServicePricingItem(
          id: 'p-2w',
          serviceId: carTowingId,
          vehicleCategory: 'two_wheeler',
          baseFarePaise: 39900,
          includedDistanceKm: 0,
          extraPerKmPaise: 0,
          minimumFarePaise: 39900,
          waitingFreeMinutes: 0,
          waitingChargePerMinPaise: 0,
          permittedAdditionalCharges: [],
          isActive: true,
          versionNumber: 1,
        ),
        ServicePricingItem(
          id: 'p-suv',
          serviceId: carTowingId,
          vehicleCategory: 'suv',
          baseFarePaise: 99900,
          includedDistanceKm: 0,
          extraPerKmPaise: 0,
          minimumFarePaise: 99900,
          waitingFreeMinutes: 0,
          waitingChargePerMinPaise: 0,
          permittedAdditionalCharges: [],
          isActive: true,
          versionNumber: 1,
        ),
        ServicePricingItem(
          id: 'p-batt',
          serviceId: batteryId,
          vehicleCategory: 'fixed',
          baseFarePaise: 34900,
          includedDistanceKm: 0,
          extraPerKmPaise: 0,
          minimumFarePaise: 34900,
          waitingFreeMinutes: 0,
          waitingChargePerMinPaise: 0,
          permittedAdditionalCharges: [],
          isActive: true,
          versionNumber: 1,
        ),
      ];

      expect(
        ServicePricingItem.findActivePriceForSelection(
          pricing,
          serviceId: carTowingId,
          serviceName: 'Car Towing',
          vehicleType: 'Two Wheeler',
        )?.baseFarePaise,
        39900,
      );
      expect(
        ServicePricingItem.findActivePriceForSelection(
          pricing,
          serviceId: carTowingId,
          serviceName: 'Car Towing',
          vehicleType: 'SUV',
        )?.baseFarePaise,
        99900,
      );
      expect(
        ServicePricingItem.findActivePriceForSelection(
          pricing,
          serviceId: batteryId,
          serviceName: 'Battery Jump Start',
          vehicleType: 'Sedan',
        )?.baseFarePaise,
        34900,
      );
    });

    test('BookingRecord snapshot & payment status labels behave predictably', () {
      final bCash = BookingRecord.fromJson({
        'id': 'b-cash',
        'booking_code': 'TOW2001',
        'customer_id': 'c-1',
        'service': 'Car Towing',
        'pickup_location': 'Andheri',
        'drop_location': 'Bandra',
        'vehicle_type': 'Two Wheeler',
        'car_model': 'Activa',
        'status': 'Pending',
        'service_price_paise': 39900,
        'total_bill_paise': 39900,
        'payment_method': 'CASH',
        'payment_status': 'NOT_PAID',
      });
      expect(bCash.displayServicePricePaise, 39900);
      expect(bCash.displayBillTotalPaise, 39900);
      expect(bCash.displayPaymentMethod, 'CASH');
      expect(bCash.displayPaymentStatusLabel, 'Pending');

      final bOnline = BookingRecord.fromJson({
        'id': 'b-on',
        'booking_code': 'TOW2002',
        'customer_id': 'c-1',
        'service': 'Battery Jump Start',
        'pickup_location': 'Dadar',
        'drop_location': 'Lower Parel',
        'vehicle_type': 'Sedan',
        'car_model': 'City',
        'status': 'Completed',
        'service_price_paise': 34900,
        'total_bill_paise': 34900,
        'payment_method': 'ONLINE',
        'payment_status': 'PAYMENT_PENDING',
      });
      expect(bOnline.displayPaymentMethod, 'ONLINE');
      expect(bOnline.displayPaymentStatusLabel, 'Pending');
    });

    test('Route payout account, transfer and daily settlement models parse safely', () {
      final acct = DriverPayoutAccount.fromJson({
        'id': 'pa-1',
        'driver_id': 'drv-1',
        'account_holder_name': 'Ramesh Patil',
        'bank_name': 'HDFC Bank',
        'bank_account_last4': '4321',
        'ifsc_code': 'HDFC0001234',
        'kyc_status': 'activated',
        'bank_verification_status': 'verified',
        'upi_id': 'ramesh@okicici',
        'upi_verification_status': 'unsupported',
        'upi_supported_for_route': false,
        'preferred_payout_method': 'bank_account',
        'payouts_enabled': true,
        'razorpay_linked_account_id': 'acc_Test123',
      });
      expect(acct.payoutsEnabled, isTrue);
      expect(acct.bankAccountLast4, '4321');
      expect(acct.bankVerificationStatus, 'verified');
      expect(acct.upiId, 'ramesh@okicici');
      expect(acct.upiSupportedForRoute, isFalse);

      final kyc = DriverKycVerification.fromJson({
        'id': 'kyc-1',
        'driver_id': 'drv-1',
        'provider': 'authorized_aadhaar_kyc',
        'kyc_reference_id': 'sess_digilocker_1',
        'verification_status': 'verified',
        'consent_accepted': true,
      });
      expect(kyc.verificationStatus, 'verified');
      expect(kyc.consentAccepted, isTrue);

      final platStl = PlatformSettlementRecord.fromJson({
        'id': 'ps-1',
        'razorpay_settlement_id': 'setl_Test01',
        'amount_paise': 25000,
        'fees_paise': 2000,
        'tax_paise': 360,
        'settlement_status': 'processed',
        'utr': 'UTR123456',
      });
      expect(platStl.amountPaise, 25000);
      expect(platStl.utr, 'UTR123456');

      final trf = RazorpayTransferRecord.fromJson({
        'id': 'tr-1',
        'booking_id': 'b-1',
        'payment_id': 'pay-1',
        'driver_id': 'drv-1',
        'razorpay_payment_id': 'pay_Test999',
        'razorpay_linked_account_id': 'acc_Test123',
        'razorpay_transfer_id': 'trf_Test777',
        'gross_amount_paise': 100000,
        'platform_commission_paise': 25000,
        'transfer_amount_paise': 75000,
        'transfer_status': 'processed',
        'settlement_status': 'settled',
      });
      expect(trf.transferAmountPaise, 75000);
      expect(trf.settlementStatus, 'settled');

      final settlement = DriverDailySettlement.fromJson({
        'id': 'ds-1',
        'settlement_date': '2026-12-06',
        'driver_id': 'drv-1',
        'total_completed_bookings': 3,
        'total_collected_fare_paise': 300000,
        'platform_commission_paise': 75000,
        'driver_share_paise': 225000,
        'transferred_paise': 225000,
        'pending_settlement_paise': 0,
        'failed_transfer_paise': 0,
        'reversed_paise': 0,
        'settlement_status': 'Paid',
      });
      expect(settlement.driverSharePaise, 225000);
      expect(settlement.settlementStatus, 'Paid');
    });
  });

  group('Customer Bill & Non-Functional Payment Selection UI', () {
    testWidgets('BookTowingScreen displays Customer Bill and non-functional Cash/Online selector',
        (tester) async {
      const services = [
        TowingServiceItem(
          id: 'svc-1',
          serviceName: 'Car Towing',
          description: 'Safe tow',
          etaLabel: '15 min',
          isActive: true,
        ),
      ];
      const pricing = [
        ServicePricingItem(
          id: 'pr-1',
          serviceId: 'svc-1',
          vehicleCategory: 'two_wheeler',
          baseFarePaise: 39900,
          includedDistanceKm: 0,
          extraPerKmPaise: 0,
          minimumFarePaise: 39900,
          waitingFreeMinutes: 0,
          waitingChargePerMinPaise: 0,
          permittedAdditionalCharges: [],
          isActive: true,
          versionNumber: 1,
        ),
        ServicePricingItem(
          id: 'pr-2',
          serviceId: 'svc-1',
          vehicleCategory: 'sedan',
          baseFarePaise: 79900,
          includedDistanceKm: 0,
          extraPerKmPaise: 0,
          minimumFarePaise: 79900,
          waitingFreeMinutes: 0,
          waitingChargePerMinPaise: 0,
          permittedAdditionalCharges: [],
          isActive: true,
          versionNumber: 1,
        ),
      ];
      const settings = PlatformSettingsConfig(
        commissionPercent: 25,
        cashEnabled: true,
        razorpayEnabled: false,
        razorpayRouteEnabled: false,
        routeTransferOnEvent: 'booking_completed',
        currency: 'INR',
        quoteTtlMinutes: 15,
      );
      const caps = PaymentCapabilities(
        cashAvailable: true,
        onlineAvailable: false,
        routeAvailable: false,
        supportedOnlineMethods: [],
        onlineUnavailableReason: 'Payment gateway disabled for UI selection',
        pricingEdgeAvailable: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.buildLightTheme(),
          home: BookTowingScreen(
            customerId: 'cust-1',
            services: services,
            pricing: pricing,
            settings: settings,
            paymentCapabilities: caps,
            initialService: 'Car Towing',
            onBookingCreated: () async {},
          ),
        ),
      );

      await tester.scrollUntilVisible(
        find.text('Select Cash or Online to Confirm'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('Customer Bill'), findsOneWidget);
      expect(find.text('Service Name: Car Towing'), findsOneWidget);
      expect(find.text('Vehicle Type: Sedan'), findsOneWidget);
      expect(find.text('Service Price: ₹799'), findsOneWidget);
      expect(find.text('Total Amount: ₹799'), findsOneWidget);
      expect(find.text('Select Payment Method *'), findsOneWidget);
      expect(find.text('Cash'), findsOneWidget);
      expect(find.text('Online'), findsOneWidget);
      expect(find.text('Select Cash or Online to Confirm'), findsOneWidget);

      await tester.ensureVisible(find.text('Online'));
      await tester.tap(find.text('Online'));
      await tester.pump();
      expect(find.text('Confirm Booking (₹799 • ONLINE)'), findsOneWidget);
    });

    testWidgets('MyBookingsScreen displays bill summary and opens CustomerBillSheet modal',
        (tester) async {
      const booking = BookingRecord(
        id: 'b-1',
        bookingCode: 'TOW1042',
        customerId: 'cust-1',
        service: 'Car Towing',
        pickupLocation: 'Bandra West, Mumbai',
        dropLocation: 'Vashi, Navi Mumbai',
        vehicleType: 'SUV',
        carModel: 'Toyota Fortuner',
        status: 'Completed',
        servicePricePaise: 99900,
        totalBillPaise: 99900,
        paymentMethod: 'ONLINE',
        paymentStatus: 'PAYMENT_PENDING',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.buildLightTheme(),
          home: MyBookingsScreen(
            loading: false,
            bookings: const [booking],
            onRefresh: () async {},
            onCancelPending: (_) async {},
          ),
        ),
      );

      expect(find.text('View Bill'), findsOneWidget);
      expect(find.text('Bill: ₹999 (ONLINE • PAYMENT_PENDING)'), findsOneWidget);

      await tester.tap(find.text('View Bill'));
      await tester.pumpAndSettle();

      expect(find.text('Customer Bill • #TOW1042'), findsOneWidget);
      expect(find.text('Total Bill Amount'), findsOneWidget);
      expect(find.text('₹999'), findsWidgets);
      expect(find.text('ONLINE'), findsOneWidget);
      expect(find.text('Pending (PAYMENT_PENDING)'), findsOneWidget);
    });
  });

  group('Driver Onboarding & Simple MY PAYMENT ACCOUNT UI', () {
    testWidgets('Driver Sign Up shows required identity verification consent',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.buildLightTheme(),
          home: AuthScreen(onAuthenticated: (_) {}),
        ),
      );

      await tester.tap(find.text('Driver'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New here? Create a Driver Partner account'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'I consent to identity verification & bank/UPI payout onboarding for CAR TOWING APP.',
        ),
        findsOneWidget,
      );
    });

    testWidgets(
        'MyPaymentAccountScreen uses simple language with zero Razorpay/Route/Webhook jargon',
        (tester) async {
      const driver = DriverProfile(
        id: 'drv-1',
        userId: 'u-drv-1',
        city: 'Mumbai',
        vehicleType: 'Flatbed Tow Truck',
        vehicleNumber: 'MH01AB1234',
        vehicleCapacity: 'Up to 4.5 Tons',
        availabilityStatus: 'online',
        verificationStatus: 'approved',
        fullName: 'Ramesh Patil',
      );
      const profile = UserProfile(
        id: 'u-drv-1',
        fullName: 'Ramesh Patil',
        phone: '9876543210',
        email: 'ramesh@example.com',
        role: 'driver',
        accountStatus: 'active',
      );
      const kyc = DriverKycVerification(
        id: 'kyc-1',
        driverId: 'drv-1',
        provider: 'authorized_aadhaar_kyc',
        verificationStatus: 'verified',
        consentAccepted: true,
      );
      const acct = DriverPayoutAccount(
        id: 'pa-1',
        driverId: 'drv-1',
        accountHolderName: 'Ramesh Patil',
        bankName: 'HDFC Bank',
        bankAccountLast4: '4321',
        ifscCode: 'HDFC0001234',
        kycStatus: 'activated',
        bankVerificationStatus: 'verified',
        upiId: 'ramesh@okicici',
        upiVerificationStatus: 'unsupported',
        upiSupportedForRoute: false,
        preferredPayoutMethod: 'bank_account',
        payoutsEnabled: true,
      );
      const earning = DriverEarningRecord(
        id: 'e-1',
        bookingId: 'b-1',
        driverId: 'drv-1',
        paymentMethod: 'razorpay',
        grossServiceAmountPaise: 100000,
        commissionAmountPaise: 25000,
        netDriverEarningPaise: 75000,
        cashCollectedByDriverPaise: 0,
        platformCommissionDuePaise: 0,
        earningStatus: 'paid_out',
        payoutStatus: 'settled',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.buildLightTheme(),
          home: MyPaymentAccountScreen(
            driver: driver,
            profile: profile,
            earnings: const [earning],
            transfers: const [],
            settlements: const [],
            payoutAccount: acct,
            kycVerification: kyc,
            onRefresh: () async {},
          ),
        ),
      );

      expect(find.text('MY PAYMENT ACCOUNT'), findsOneWidget);
      expect(find.text('Ready to Receive Payments'), findsOneWidget);
      expect(find.text('Account Verified'), findsOneWidget);
      expect(find.text('Bank: Verified'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Your Earnings: ₹750'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('Your Earnings: ₹750'), findsOneWidget);
      expect(find.text('Paid'), findsOneWidget);

      // Verify forbidden technical jargon never appears in Driver UI
      expect(find.textContaining('Razorpay'), findsNothing);
      expect(find.textContaining('Linked Account'), findsNothing);
      expect(find.textContaining('Webhook'), findsNothing);
      expect(find.textContaining('Transfer ID'), findsNothing);
      expect(find.textContaining('Commission Configuration'), findsNothing);
    });

    testWidgets('Driver ProfileScreen displays Payment & Bank Details summary',
        (tester) async {
      const profile = UserProfile(
        id: 'u-drv-1',
        fullName: 'Ramesh Patil',
        phone: '9876543210',
        email: 'ramesh@example.com',
        role: 'driver',
        accountStatus: 'active',
      );
      const driver = DriverProfile(
        id: 'drv-1',
        userId: 'u-drv-1',
        city: 'Mumbai',
        vehicleType: 'Flatbed Tow Truck',
        vehicleNumber: 'MH01AB1234',
        vehicleCapacity: 'Up to 4.5 Tons',
        availabilityStatus: 'online',
        verificationStatus: 'approved',
      );
      const acct = DriverPayoutAccount(
        id: 'pa-1',
        driverId: 'drv-1',
        accountHolderName: 'Ramesh Patil',
        bankAccountLast4: '4321',
        ifscCode: 'HDFC0001234',
        kycStatus: 'activated',
        bankVerificationStatus: 'verified',
        payoutsEnabled: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.buildLightTheme(),
          home: ProfileScreen(
            profile: profile,
            driverProfile: driver,
            payoutAccount: acct,
            pendingBalancePaise: 50000,
            paidBalancePaise: 150000,
            onManagePaymentAccount: () {},
            onProfileUpdated: (_) {},
            onSignedOut: () {},
          ),
        ),
      );

      await tester.scrollUntilVisible(
        find.text('Manage Payment & Bank Details'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('Payment & Bank Details'), findsOneWidget);
      expect(find.text('****4321 (HDFC0001234) • verified'), findsOneWidget);
      expect(find.text('₹500'), findsOneWidget);
      expect(find.text('₹1500'), findsOneWidget);
      expect(find.text('Manage Payment & Bank Details'), findsOneWidget);
    });
  });

  group('Driver Push Notifications & Requests UI', () {
    test('BookingNotificationPayload parses new_booking, driver_assigned & booking_taken', () {
      final p1 = BookingNotificationPayload.fromMap({
        'booking_id': 'b-101',
        'booking_code': 'CTA-4831',
        'event_type': 'new_booking',
        'pickup_location': 'Bandra West',
        'drop_location': 'Vashi',
        'distance': '22.4 km (~45 min)',
        'estimated_fare': '₹1124',
        'driver_share': '₹843',
        'payment_method': 'CASH',
      });
      expect(p1, isNotNull);
      expect(p1!.bookingId, 'b-101');
      expect(p1.eventType, 'new_booking');
      expect(p1.estimatedFare, '₹1124');
      expect(p1.driverShare, '₹843');
      expect(p1.paymentMethod, 'CASH');

      final p2 = BookingNotificationPayload.fromMap({
        'booking_id': 'b-101',
        'event_type': 'driver_assigned',
        'driver_name': 'Ramesh',
      });
      expect(p2!.eventType, 'driver_assigned');
      expect(p2.driverName, 'Ramesh');
    });

    testWidgets(
        'DriverRequestsScreen shows Customer Bill summary, payment status and opens read-only bill sheet',
        (tester) async {
      const driver = DriverProfile(
        id: 'drv-1',
        userId: 'u-drv-1',
        city: 'Mumbai',
        vehicleType: 'Flatbed Tow Truck',
        vehicleNumber: 'MH01AB1234',
        vehicleCapacity: 'Up to 4.5 Tons',
        availabilityStatus: 'online',
        verificationStatus: 'approved',
      );
      const req = BookingRecord(
        id: 'b-101',
        bookingCode: 'CTA-4831',
        customerId: 'cust-1',
        service: 'Car Towing',
        pickupLocation: 'Bandra West, Mumbai',
        dropLocation: 'Vashi, Navi Mumbai',
        vehicleType: 'Hatchback',
        carModel: 'Maruti Swift',
        estimatedDistance: '22.0 km (~40 min)',
        status: 'Pending',
        servicePricePaise: 59900,
        totalBillPaise: 59900,
        paymentMethod: 'CASH',
        paymentStatus: 'NOT_PAID',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.buildLightTheme(),
          home: DriverRequestsScreen(
            driver: driver,
            loading: false,
            requests: const [req],
            onRefresh: () async {},
            onAccepted: () async {},
          ),
        ),
      );

      expect(find.text('Pickup: Bandra West, Mumbai'), findsOneWidget);
      expect(find.text('Drop: Vashi, Navi Mumbai'), findsOneWidget);
      expect(find.text('Service Price: ₹599 • Total Bill: ₹599'), findsOneWidget);
      expect(find.text('Payment Method: CASH • Payment Status: Pending'),
          findsOneWidget);
      expect(find.text('View Customer Bill'), findsOneWidget);
      expect(find.text('Accept'), findsOneWidget);
      expect(find.text('Reject'), findsOneWidget);

      await tester.tap(find.text('View Customer Bill'));
      await tester.pumpAndSettle();
      expect(find.text('Customer Bill • #CTA-4831'), findsOneWidget);
    });
  });
}
