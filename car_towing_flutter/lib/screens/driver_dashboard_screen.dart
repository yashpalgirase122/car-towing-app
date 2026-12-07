import 'dart:async';
import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../models/app_models.dart';
import '../services/location_service.dart';
import '../services/native_bridge.dart';
import '../services/push_notification_service.dart';
import '../services/realtime_service.dart';
import '../services/supabase_service.dart';
import '../widgets/brand_widgets.dart';
import '../widgets/customer_bill_sheet.dart';
import 'driver_requests_screen.dart';
import 'profile_screen.dart';

class DriverDashboardScreen extends StatefulWidget {
  const DriverDashboardScreen({
    super.key,
    required this.profile,
    this.initialDriver,
    required this.onProfileUpdated,
    required this.onSignedOut,
  });

  final UserProfile profile;
  final DriverProfile? initialDriver;
  final void Function(UserProfile updated) onProfileUpdated;
  final VoidCallback onSignedOut;

  @override
  State<DriverDashboardScreen> createState() => _DriverDashboardScreenState();
}

class _DriverDashboardScreenState extends State<DriverDashboardScreen>
    with WidgetsBindingObserver {
  int _tabIndex = 0;
  DriverProfile? _driver;
  List<BookingRecord> _bookings = const [];
  Set<String> _rejectedIds = const {};
  List<DriverEarningRecord> _earnings = const [];
  List<RazorpayTransferRecord> _transfers = const [];
  List<DriverDailySettlement> _settlements = const [];
  DriverPayoutAccount? _payoutAccount;
  DriverKycVerification? _kycVerification;

  LatLngPoint? _currentGps;
  String? _gpsStatusMsg;

  bool _loading = true;
  bool _toggling = false;
  bool _updatingJob = false;

  StreamSubscription<RealtimeSyncEvent>? _rtSub;
  StreamSubscription<BookingNotificationPayload>? _pushOpenSub;
  StreamSubscription<BookingNotificationPayload>? _pushFgSub;
  Timer? _pollTimer;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _driver = widget.initialDriver;
    _loadDriverData();
    _rtSub = RealtimeSyncService.instance.events.listen((evt) {
      if (!mounted) return;
      if (evt.table == 'bookings' ||
          evt.table == 'drivers' ||
          evt.table == 'driver_earnings' ||
          evt.table == 'razorpay_transfers' ||
          evt.table == 'driver_daily_settlements' ||
          evt.table == 'driver_payout_accounts' ||
          evt.table == 'driver_kyc_verifications') {
        _scheduleSilentRefresh();
      }
    });
    _pushOpenSub =
        PushNotificationService.instance.openedStream.listen(_handleOpenedPush);
    _pushFgSub =
        PushNotificationService.instance.foregroundStream.listen(_handleForegroundPush);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pending = PushNotificationService.instance.consumePendingNotification();
      if (pending != null && mounted) {
        _handleOpenedPush(pending);
      }
    });
    _pollTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) _loadDriverData(silent: true);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _rtSub?.cancel();
    _pushOpenSub?.cancel();
    _pushFgSub?.cancel();
    _pollTimer?.cancel();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _handleForegroundPush(BookingNotificationPayload payload) async {
    if (!mounted) return;
    await _loadDriverData(silent: true);
    if (!mounted) return;
    if (payload.eventType.startsWith('payout_')) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            payload.body ?? payload.title ?? 'Payout status updated.',
          ),
          action: SnackBarAction(
            label: 'View',
            onPressed: () {
              if (mounted) setState(() => _tabIndex = 2);
            },
          ),
        ),
      );
      return;
    }
    if (payload.eventType == 'booking_taken') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            payload.body ??
                'Booking ${payload.bookingCode ?? ''} was claimed by another driver and is no longer available.',
          ),
        ),
      );
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          payload.title ?? 'New booking request ${payload.bookingCode ?? ''}',
        ),
        action: SnackBarAction(
          label: 'View',
          onPressed: () => _handleOpenedPush(payload),
        ),
      ),
    );
  }

  Future<void> _handleOpenedPush(BookingNotificationPayload payload) async {
    if (!mounted) return;
    if (payload.eventType.startsWith('payout_')) {
      setState(() => _tabIndex = 2);
      await _loadDriverData(silent: true);
      return;
    }
    setState(() => _tabIndex = 1);
    await _loadDriverData(silent: true);
    if (!mounted) return;

    if (payload.eventType == 'booking_taken') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            payload.body ??
                'This booking has already been accepted by another driver and is no longer available.',
          ),
        ),
      );
      return;
    }

    BookingRecord? matched =
        _bookings.where((b) => b.id == payload.bookingId).firstOrNull;
    matched ??= await SupabaseService.instance.fetchBookingById(payload.bookingId);
    if (!mounted) return;

    if (matched != null && (matched.status != 'Pending' || matched.driverId != null)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Booking ${matched.displayCode} is already ${matched.status} and is no longer available.',
          ),
        ),
      );
      return;
    }

    var busy = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text(
            'Booking Request ${matched?.displayCode ?? payload.bookingCode ?? ''}',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Service: ${matched?.service ?? 'Car Towing'}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                '${matched?.vehicleType ?? payload.vehicleType ?? ''} • ${matched?.carModel ?? payload.carModel ?? ''}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Text('Pickup: ${matched?.pickupLocation ?? payload.pickupLocation ?? '-'}'),
              Text('Drop: ${matched?.dropLocation ?? payload.dropLocation ?? '-'}'),
              const SizedBox(height: 6),
              Text(
                'Distance: ${matched?.estimatedDistance ?? payload.distance ?? 'N/A'}',
              ),
              if (matched?.displayBillTotalPaise != null ||
                  payload.estimatedFare != null) ...[
                const SizedBox(height: 4),
                Text(
                  'Total Bill: ${matched?.displayBillTotalPaise != null ? ServicePricingItem.formatInr(matched!.displayBillTotalPaise!) : payload.estimatedFare}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy900,
                  ),
                ),
                Text(
                  'Payment: ${matched?.displayPaymentMethod ?? payload.paymentMethod ?? 'CASH'} • Status: ${matched?.displayPaymentStatusLabel ?? 'Pending'}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                    color: AppColors.orange600,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () async {
                      setModalState(() => busy = true);
                      try {
                        await SupabaseService.instance
                            .rejectBooking(payload.bookingId);
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        await _loadDriverData();
                      } catch (err) {
                        setModalState(() => busy = false);
                        if (!ctx.mounted) return;
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          SnackBar(
                            content: Text(
                                SupabaseService.instance.friendlyError(err)),
                          ),
                        );
                      }
                    },
              child: const Text('Reject'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setModalState(() => busy = true);
                      try {
                        await SupabaseService.instance
                            .acceptBooking(payload.bookingId);
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        setState(() => _tabIndex = 0);
                        await _loadDriverData();
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Booking accepted.')),
                        );
                      } catch (err) {
                        setModalState(() => busy = false);
                        if (!ctx.mounted) return;
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          SnackBar(
                            content: Text(
                                SupabaseService.instance.friendlyError(err)),
                          ),
                        );
                      }
                    },
              child: Text(busy ? 'Accepting...' : 'Accept Booking'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadDriverData(silent: true);
    }
  }

  void _scheduleSilentRefresh() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted) _loadDriverData(silent: true);
    });
  }

  Future<void> _loadDriverData({bool silent = false}) async {
    if (_driver == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (!silent) setState(() => _loading = true);
    try {
      final data =
          await SupabaseService.instance.fetchDriverData(_driver!.id);
      if (!mounted) return;
      setState(() {
        _bookings = data.bookings;
        _rejectedIds = data.rejectedBookingIds;
        _earnings = data.earnings;
        _transfers = data.transfers;
        _settlements = data.settlements;
        _payoutAccount = data.payoutAccount;
        _kycVerification = data.kycVerification;
        _loading = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() => _loading = false);
      if (!silent) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(SupabaseService.instance.friendlyError(err))),
        );
      }
    }
  }

  Future<void> _toggleOnline(bool nextOnline) async {
    final drv = _driver;
    if (drv == null) return;
    if (!drv.isApproved) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Only approved active drivers can go Online.'),
        ),
      );
      return;
    }

    setState(() => _toggling = true);
    try {
      if (nextOnline) {
        try {
          final fix = await NativeBridge.getCurrentLocation();
          _currentGps = LatLngPoint(fix.lat, fix.lng).normalized();
          _gpsStatusMsg =
              'GPS verified at ${fix.lat.toStringAsFixed(4)}, ${fix.lng.toStringAsFixed(4)}';
          try {
            await SupabaseService.instance
                .updateMyDriverLocation(_currentGps!.lat, _currentGps!.lng);
          } catch (_) {}
        } catch (gpsErr) {
          _gpsStatusMsg = SupabaseService.instance.friendlyError(gpsErr);
        }
      } else {
        _gpsStatusMsg = 'Offline — GPS sharing paused.';
      }

      final updated =
          await SupabaseService.instance.toggleDriverOnline(drv.id, nextOnline);
      if (!mounted) return;
      setState(() {
        _driver = DriverProfile(
          id: updated.id,
          userId: updated.userId,
          city: updated.city,
          vehicleType: updated.vehicleType,
          vehicleNumber: updated.vehicleNumber,
          vehicleCapacity: updated.vehicleCapacity,
          availabilityStatus: updated.availabilityStatus,
          verificationStatus: updated.verificationStatus,
          fullName: widget.profile.fullName,
          phone: widget.profile.phone,
          email: widget.profile.email,
          accountStatus: widget.profile.accountStatus,
        );
      });
      await _loadDriverData();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(SupabaseService.instance.friendlyError(err))),
      );
    } finally {
      if (mounted) setState(() => _toggling = false);
    }
  }

  Future<void> _refreshGps() async {
    try {
      final fix = await NativeBridge.getCurrentLocation();
      if (!mounted) return;
      setState(() {
        _currentGps = LatLngPoint(fix.lat, fix.lng).normalized();
        _gpsStatusMsg =
            'Live GPS active (${fix.lat.toStringAsFixed(4)}, ${fix.lng.toStringAsFixed(4)})';
      });
      try {
        await SupabaseService.instance
            .updateMyDriverLocation(_currentGps!.lat, _currentGps!.lng);
      } catch (_) {}
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(SupabaseService.instance.friendlyError(err))),
      );
    }
  }

  Future<void> _updateActiveStatus(String bookingId, String nextStatus) async {
    setState(() => _updatingJob = true);
    try {
      await SupabaseService.instance
          .updateDriverBookingStatus(bookingId, nextStatus);
      await _loadDriverData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Booking updated to $nextStatus')),
      );
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(SupabaseService.instance.friendlyError(err))),
      );
    } finally {
      if (mounted) setState(() => _updatingJob = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final drv = _driver;
    if (drv == null) {
      return _DriverSetupPrompt(
        profile: widget.profile,
        onCompleted: (created) {
          setState(() => _driver = created);
          _loadDriverData();
        },
        onSignedOut: widget.onSignedOut,
      );
    }

    final pendingRequests = _bookings.where((b) {
      return b.status == 'Pending' &&
          b.driverId == null &&
          !_rejectedIds.contains(b.id);
    }).toList();

    final activeJob = _bookings.where((b) {
      return b.driverId == drv.id &&
          (b.status == 'Accepted' || b.status == 'In Progress');
    }).firstOrNull;

    final completedJobs = _bookings
        .where((b) => b.driverId == drv.id && b.status == 'Completed')
        .toList();

    final netEarnedPaise = _earnings
        .where((e) => e.earningStatus != 'voided')
        .fold<int>(0, (sum, e) => sum + e.netDriverEarningPaise);

    final nowLocal = DateTime.now();
    final todayEarnedPaise = _earnings.where((e) {
      if (e.earningStatus == 'voided' || e.createdAt == null) return false;
      final local = e.createdAt!.toLocal();
      return local.year == nowLocal.year &&
          local.month == nowLocal.month &&
          local.day == nowLocal.day;
    }).fold<int>(0, (sum, e) => sum + e.netDriverEarningPaise);

    final pages = [
      Scaffold(
        backgroundColor: AppColors.surfaceBg,
        body: RefreshIndicator(
          onRefresh: () => _loadDriverData(),
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(18, 48, 18, 22),
                decoration: const BoxDecoration(
                  color: AppColors.navy900,
                  borderRadius:
                      BorderRadius.vertical(bottom: Radius.circular(26)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'DRIVER DASHBOARD',
                          style: TextStyle(
                            color: AppColors.orange500,
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                            letterSpacing: 0.7,
                          ),
                        ),
                        StatusPill(label: drv.verificationStatus),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      widget.profile.fullName,
                      style: const TextStyle(
                        color: AppColors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${drv.vehicleType} • ${drv.vehicleNumber}',
                      style:
                          const TextStyle(color: Color(0xCCFFFFFF), fontSize: 13),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: AppColors.white.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  drv.isOnline ? 'Online' : 'Offline',
                                  style: const TextStyle(
                                    color: AppColors.white,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15,
                                  ),
                                ),
                                Text(
                                  drv.isApproved
                                      ? 'Live requests synced automatically'
                                      : 'Awaiting admin verification',
                                  style: const TextStyle(
                                    color: Color(0xB8FFFFFF),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: drv.isOnline,
                            activeThumbColor: AppColors.orange500,
                            onChanged: _toggling ? null : _toggleOnline,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _MetricCard(
                            label: 'Open Requests',
                            value: '${pendingRequests.length}',
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _MetricCard(
                            label: 'Completed Jobs',
                            value: '${completedJobs.length}',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _MetricCard(
                            label: "Today's Earnings",
                            value:
                                ServicePricingItem.formatInr(todayEarnedPaise),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _MetricCard(
                            label: 'Total Earnings',
                            value: ServicePricingItem.formatInr(netEarnedPaise),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            const Icon(Icons.gps_fixed,
                                color: AppColors.orange500),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _gpsStatusMsg ??
                                    (_currentGps != null
                                        ? 'GPS: ${_currentGps!.lat.toStringAsFixed(4)}, ${_currentGps!.lng.toStringAsFixed(4)}'
                                        : 'Tap GPS check to confirm device coordinates.'),
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                            TextButton(
                              onPressed: _refreshGps,
                              child: const Text('Check GPS'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (activeJob != null) ...[
                      const SizedBox(height: 14),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Active Job ${activeJob.displayCode}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15,
                                    ),
                                  ),
                                  StatusPill(label: activeJob.status),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                  '${activeJob.service} • ${activeJob.vehicleType} (${activeJob.carModel})'),
                              const SizedBox(height: 4),
                              Text(
                                '${activeJob.pickupLocation} → ${activeJob.dropLocation}',
                                style: const TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 12.5,
                                ),
                              ),
                              if (activeJob.displayBillTotalPaise != null ||
                                  activeJob.displayPaymentMethod != null) ...[
                                const SizedBox(height: 8),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF6F7FB),
                                    borderRadius: BorderRadius.circular(10),
                                    border:
                                        Border.all(color: AppColors.border),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Service Price: ${activeJob.displayServicePricePaise != null ? ServicePricingItem.formatInr(activeJob.displayServicePricePaise!) : '-'} • Total Bill: ${activeJob.displayBillTotalPaise != null ? ServicePricingItem.formatInr(activeJob.displayBillTotalPaise!) : '-'}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12.5,
                                          color: AppColors.navy900,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Payment Method: ${activeJob.displayPaymentMethod ?? '-'} • Status: ${activeJob.displayPaymentStatusLabel}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 12,
                                          color: AppColors.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                onPressed: () => CustomerBillSheet.show(
                                    context, activeJob),
                                icon: const Icon(
                                  Icons.receipt_long_outlined,
                                  size: 16,
                                ),
                                label: const Text('View Customer Bill'),
                              ),
                              const SizedBox(height: 10),
                              if (activeJob.status == 'Accepted') ...[
                                OutlinedButton(
                                  onPressed: _updatingJob
                                      ? null
                                      : () => _updateActiveStatus(
                                            activeJob.id,
                                            'In Progress',
                                          ),
                                  child: const Text(
                                      'Start Assistance (In Progress)'),
                                ),
                                const SizedBox(height: 8),
                              ],
                              FilledButton(
                                onPressed: _updatingJob
                                    ? null
                                    : () => _updateActiveStatus(
                                          activeJob.id,
                                          'Completed',
                                        ),
                                child: Text(
                                  _updatingJob
                                      ? 'Updating...'
                                      : 'Mark Completed',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (completedJobs.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      const Text(
                        'Completed Jobs & Customer Bills',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                          color: AppColors.navy900,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final job in completedJobs.take(8))
                        Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${job.displayCode} • ${job.service}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    StatusPill(label: job.status),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${job.vehicleType} • ${job.carModel}',
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Total Bill: ${job.displayBillTotalPaise != null ? ServicePricingItem.formatInr(job.displayBillTotalPaise!) : '-'} • Method: ${job.displayPaymentMethod ?? '-'} • Payment: ${job.displayPaymentStatusLabel}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                    color: AppColors.navy900,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      CustomerBillSheet.show(context, job),
                                  icon: const Icon(
                                    Icons.receipt_long_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('View Bill'),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      DriverRequestsScreen(
        driver: drv,
        loading: _loading,
        requests: pendingRequests,
        onRefresh: () => _loadDriverData(),
        onAccepted: () async {
          await _loadDriverData();
          if (mounted) setState(() => _tabIndex = 0);
        },
      ),
      MyPaymentAccountScreen(
        driver: drv,
        profile: widget.profile,
        earnings: _earnings,
        transfers: _transfers,
        settlements: _settlements,
        payoutAccount: _payoutAccount,
        kycVerification: _kycVerification,
        onRefresh: () => _loadDriverData(),
      ),
      ProfileScreen(
        profile: widget.profile,
        driverProfile: drv,
        payoutAccount: _payoutAccount,
        kycVerification: _kycVerification,
        pendingBalancePaise: _earnings
            .where((e) =>
                e.earningStatus != 'voided' &&
                (e.payoutStatus == 'pending' || e.payoutStatus == 'processing'))
            .fold<int>(0, (sum, e) => sum + e.netDriverEarningPaise),
        paidBalancePaise: _earnings
            .where((e) =>
                e.earningStatus != 'voided' &&
                (e.payoutStatus == 'settled' ||
                    e.payoutStatus == 'paid' ||
                    e.payoutStatus == 'completed'))
            .fold<int>(0, (sum, e) => sum + e.netDriverEarningPaise),
        onManagePaymentAccount: () => setState(() => _tabIndex = 2),
        onProfileUpdated: widget.onProfileUpdated,
        onSignedOut: widget.onSignedOut,
      ),
    ];

    return Scaffold(
      body: IndexedStack(index: _tabIndex, children: pages),
      bottomNavigationBar: NavigationBar(
        backgroundColor: AppColors.white,
        indicatorColor: AppColors.orangeSoft,
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon:
                Icon(Icons.dashboard_rounded, color: AppColors.orange500),
            label: 'Dashboard',
          ),
          NavigationDestination(
            icon: Icon(Icons.assignment_outlined),
            selectedIcon:
                Icon(Icons.assignment_rounded, color: AppColors.orange500),
            label: 'Requests',
          ),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet_rounded,
                color: AppColors.orange500),
            label: 'My Payment',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person_rounded, color: AppColors.orange500),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}

class MyPaymentAccountScreen extends StatefulWidget {
  const MyPaymentAccountScreen({
    super.key,
    required this.driver,
    required this.profile,
    required this.earnings,
    required this.transfers,
    required this.settlements,
    required this.payoutAccount,
    this.kycVerification,
    required this.onRefresh,
  });

  final DriverProfile driver;
  final UserProfile profile;
  final List<DriverEarningRecord> earnings;
  final List<RazorpayTransferRecord> transfers;
  final List<DriverDailySettlement> settlements;
  final DriverPayoutAccount? payoutAccount;
  final DriverKycVerification? kycVerification;
  final Future<void> Function() onRefresh;

  @override
  State<MyPaymentAccountScreen> createState() => _MyPaymentAccountScreenState();
}

class _MyPaymentAccountScreenState extends State<MyPaymentAccountScreen> {
  bool _syncing = false;

  String _simpleIdentityStatus(DriverKycVerification? kyc) {
    switch (kyc?.verificationStatus) {
      case 'verified':
        return 'Account Verified';
      case 'pending':
        return 'Verification Pending';
      case 'failed':
        return 'Verification Failed';
      default:
        return 'Complete Verification';
    }
  }

  String _simpleBankStatus(DriverPayoutAccount? acct) {
    if (acct == null || acct.bankAccountLast4 == '0000') {
      return 'Complete Verification';
    }
    if (acct.payoutsEnabled || acct.bankVerificationStatus == 'verified') {
      return 'Verified';
    }
    if (acct.bankVerificationStatus == 'failed' || acct.kycStatus == 'suspended') {
      return 'Failed';
    }
    return 'Pending';
  }

  String _simpleUpiStatus(DriverPayoutAccount? acct) {
    if (acct == null || acct.upiId == null || acct.upiId!.isEmpty) {
      return 'Not Added';
    }
    if (!acct.upiSupportedForRoute || acct.upiVerificationStatus == 'unsupported') {
      return 'Bank Payout Only';
    }
    switch (acct.upiVerificationStatus) {
      case 'verified':
        return 'Verified';
      case 'failed':
        return 'Failed';
      default:
        return 'Pending';
    }
  }

  String _simpleTransferStatus(String rawStatus) {
    switch (rawStatus) {
      case 'settled':
      case 'paid':
      case 'completed':
      case 'Paid':
        return 'Paid';
      case 'processing':
      case 'processed':
      case 'Processing':
        return 'Processing';
      case 'failed':
      case 'Failed':
        return 'Failed';
      case 'reversed':
      case 'Reversed':
      case 'cancelled':
        return 'Reversed';
      default:
        return 'Pending';
    }
  }

  Future<void> _startOrSyncIdentityKyc() async {
    setState(() => _syncing = true);
    try {
      final res = await SupabaseService.instance.startDriverIdentityKyc(
        consentAccepted: true,
        action: 'start_kyc',
      );
      if (!mounted) return;
      if (res.hostedUrl != null && res.hostedUrl!.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Continue verification in browser: ${res.hostedUrl}')),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              res.reason ?? 'Identity verification consent recorded.',
            ),
          ),
        );
      }
      await widget.onRefresh();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(SupabaseService.instance.friendlyError(err))),
      );
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _refreshPayoutStatus() async {
    setState(() => _syncing = true);
    try {
      await SupabaseService.instance.syncDriverLinkedAccount(widget.driver.id);
      await widget.onRefresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Account status refreshed.')),
      );
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(SupabaseService.instance.friendlyError(err))),
      );
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _openBankOnboardingDialog() async {
    final holderCtrl = TextEditingController(
      text: widget.payoutAccount?.accountHolderName ?? widget.profile.fullName,
    );
    final bankCtrl =
        TextEditingController(text: widget.payoutAccount?.bankName ?? '');
    final acctCtrl = TextEditingController();
    final confirmAcctCtrl = TextEditingController();
    final ifscCtrl =
        TextEditingController(text: widget.payoutAccount?.ifscCode == 'PENDINGIFSC'
            ? ''
            : (widget.payoutAccount?.ifscCode ?? ''));
    final emailCtrl = TextEditingController(text: widget.profile.email);
    final phoneCtrl = TextEditingController(text: widget.profile.phone);
    final formKey = GlobalKey<FormState>();
    bool consent = false;
    bool saving = false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Connect Bank Account'),
          content: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Enter your bank account details to receive automatic trip payouts safely.',
                    style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: holderCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Account Holder Name *'),
                    validator: (v) =>
                        (v == null || v.trim().length < 2) ? 'Required' : null,
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: bankCtrl,
                    decoration: const InputDecoration(labelText: 'Bank Name'),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: acctCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'Bank Account Number *'),
                    validator: (v) {
                      final cleaned = (v ?? '').trim();
                      if (!RegExp(r'^\d{9,18}$').hasMatch(cleaned)) {
                        return 'Enter 9 to 18 numeric digits';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: confirmAcctCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'Confirm Account Number *'),
                    validator: (v) {
                      if ((v ?? '').trim() != acctCtrl.text.trim()) {
                        return 'Account numbers do not match';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: ifscCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                        labelText: 'IFSC Code (e.g. HDFC0001234) *'),
                    validator: (v) {
                      final cleaned = (v ?? '').trim().toUpperCase();
                      if (!RegExp(r'^[A-Z]{4}0[A-Z0-9]{6}$').hasMatch(cleaned)) {
                        return 'Invalid 11-character IFSC format';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: emailCtrl,
                    decoration: const InputDecoration(labelText: 'Contact Email *'),
                    validator: (v) =>
                        (v == null || !v.contains('@')) ? 'Valid email required' : null,
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: phoneCtrl,
                    decoration: const InputDecoration(labelText: 'Contact Phone *'),
                    validator: (v) =>
                        (v == null || v.trim().length < 8) ? 'Required' : null,
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: consent,
                    title: const Text(
                      'I authorize CAR TOWING APP to verify this bank account and deposit my trip earnings here.',
                      style: TextStyle(fontSize: 11.5),
                    ),
                    onChanged: saving
                        ? null
                        : (v) => setModalState(() => consent = v == true),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: (saving || !consent)
                  ? null
                  : () async {
                      if (!(formKey.currentState?.validate() ?? false)) return;
                      setModalState(() => saving = true);
                      try {
                        await SupabaseService.instance
                            .onboardDriverLinkedAccount(
                          driverId: widget.driver.id,
                          accountHolderName: holderCtrl.text.trim(),
                          bankName: bankCtrl.text.trim(),
                          accountNumber: acctCtrl.text.trim(),
                          confirmAccountNumber: confirmAcctCtrl.text.trim(),
                          ifscCode: ifscCtrl.text.trim().toUpperCase(),
                          email: emailCtrl.text.trim(),
                          phone: phoneCtrl.text.trim(),
                          consentAccepted: true,
                        );
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx, true);
                      } catch (err) {
                        setModalState(() => saving = false);
                        if (!ctx.mounted) return;
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          SnackBar(
                            content: Text(
                                SupabaseService.instance.friendlyError(err)),
                          ),
                        );
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Save Bank Account'),
            ),
          ],
        ),
      ),
    );
    holderCtrl.dispose();
    bankCtrl.dispose();
    acctCtrl.dispose();
    confirmAcctCtrl.dispose();
    ifscCtrl.dispose();
    emailCtrl.dispose();
    phoneCtrl.dispose();

    if (saved == true) {
      await widget.onRefresh();
    }
  }

  Future<void> _openUpiDialog() async {
    final upiCtrl = TextEditingController(text: widget.payoutAccount?.upiId ?? '');
    final formKey = GlobalKey<FormState>();
    bool saving = false;
    final resMsg = await showDialog<String?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Connect UPI ID'),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Enter your UPI ID (e.g. driver@okicici). Note: If direct UPI payouts are unavailable, verified Bank Account will remain your active payout destination.',
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: upiCtrl,
                  decoration: const InputDecoration(
                    labelText: 'UPI ID *',
                    hintText: 'driver@upi',
                  ),
                  validator: (v) {
                    final cleaned = (v ?? '').trim();
                    if (!RegExp(r'^[a-zA-Z0-9._-]{2,256}@[a-zA-Z]{2,64}$')
                        .hasMatch(cleaned)) {
                      return 'Enter a valid UPI ID (e.g. name@bank)';
                    }
                    return null;
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (!(formKey.currentState?.validate() ?? false)) return;
                      setModalState(() => saving = true);
                      try {
                        final res = await SupabaseService.instance
                            .onboardDriverUpiAccount(
                          driverId: widget.driver.id,
                          upiId: upiCtrl.text.trim(),
                        );
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx, res.message ?? 'UPI ID saved.');
                      } catch (err) {
                        setModalState(() => saving = false);
                        if (!ctx.mounted) return;
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          SnackBar(
                            content: Text(
                                SupabaseService.instance.friendlyError(err)),
                          ),
                        );
                      }
                    },
              child: Text(saving ? 'Checking...' : 'Save UPI ID'),
            ),
          ],
        ),
      ),
    );
    upiCtrl.dispose();
    if (resMsg != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(resMsg)));
      await widget.onRefresh();
    }
  }

  Future<void> _changePreferredMethod(String method) async {
    setState(() => _syncing = true);
    try {
      await SupabaseService.instance.setDriverPreferredPayoutMethod(
        driverId: widget.driver.id,
        preferredMethod: method,
      );
      await widget.onRefresh();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(SupabaseService.instance.friendlyError(err))),
      );
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final validEarnings =
        widget.earnings.where((e) => e.earningStatus != 'voided').toList();
    final nowLocal = DateTime.now();
    final todayEarnings = validEarnings.where((e) {
      if (e.createdAt == null) return false;
      final local = e.createdAt!.toLocal();
      return local.year == nowLocal.year &&
          local.month == nowLocal.month &&
          local.day == nowLocal.day;
    }).fold<int>(0, (sum, e) => sum + e.netDriverEarningPaise);
    final totalEarnings = validEarnings.fold<int>(
        0, (sum, e) => sum + e.netDriverEarningPaise);
    final pendingPayout = validEarnings
        .where((e) => e.payoutStatus == 'pending')
        .fold<int>(0, (sum, e) => sum + e.netDriverEarningPaise);
    final processingPayout = validEarnings
        .where((e) => e.payoutStatus == 'processing')
        .fold<int>(0, (sum, e) => sum + e.netDriverEarningPaise);
    final receivedPayout = validEarnings
        .where((e) =>
            e.payoutStatus == 'settled' ||
            e.payoutStatus == 'paid' ||
            e.payoutStatus == 'completed')
        .fold<int>(0, (sum, e) => sum + e.netDriverEarningPaise);
    final failedPayout = validEarnings
        .where((e) => e.payoutStatus == 'failed')
        .fold<int>(0, (sum, e) => sum + e.netDriverEarningPaise);

    final acct = widget.payoutAccount;
    final kyc = widget.kycVerification;
    final identityLabel = _simpleIdentityStatus(kyc);
    final bankLabel = _simpleBankStatus(acct);
    final upiLabel = _simpleUpiStatus(acct);
    final readyToReceive = (acct?.payoutsEnabled ?? false) &&
        widget.driver.isApproved &&
        (kyc == null || kyc.verificationStatus == 'verified');

    return Scaffold(
      backgroundColor: AppColors.surfaceBg,
      appBar: AppBar(
        title: const Text('MY PAYMENT ACCOUNT'),
        actions: [
          IconButton(
            onPressed: widget.onRefresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: widget.onRefresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Account Readiness',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: AppColors.navy900,
                          ),
                        ),
                        StatusPill(
                          label: readyToReceive
                              ? 'Ready to Receive Payments'
                              : (bankLabel == 'Pending' ||
                                      identityLabel == 'Verification Pending')
                                  ? 'Verification Pending'
                                  : 'Complete Verification',
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('1. Identity Verification (Aadhaar)',
                            style: TextStyle(fontWeight: FontWeight.w600)),
                        StatusPill(label: identityLabel),
                      ],
                    ),
                    if (kyc?.failureReason != null &&
                        kyc!.failureReason!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        kyc.failureReason!,
                        style: const TextStyle(
                            fontSize: 11.5, color: AppColors.textMuted),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _syncing ? null : _startOrSyncIdentityKyc,
                          icon: const Icon(Icons.verified_user_outlined, size: 16),
                          label: Text(
                            kyc?.verificationStatus == 'verified'
                                ? 'Identity Verified'
                                : 'Verify Identity',
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          acct != null && acct.bankAccountLast4 != '0000'
                              ? '2. Bank Account (****${acct.bankAccountLast4})'
                              : '2. Bank Account',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        StatusPill(label: 'Bank: $bankLabel'),
                      ],
                    ),
                    if (acct != null && acct.bankAccountLast4 != '0000')
                      Text(
                        '${acct.accountHolderName} · IFSC ${acct.ifscCode}',
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.textMuted),
                      ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          acct?.upiId != null && acct!.upiId!.isNotEmpty
                              ? '3. UPI ID (${acct.upiId})'
                              : '3. UPI ID',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        StatusPill(label: 'UPI: $upiLabel'),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Preferred Payment Method: ${acct?.preferredPayoutMethod == 'upi' && (acct?.upiSupportedForRoute ?? false) ? 'UPI ID' : 'Bank Account'}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                          color: AppColors.navy900),
                    ),
                    if (acct != null && !acct.upiSupportedForRoute)
                      const Text(
                        'Automated payouts deposit directly into your verified Bank Account.',
                        style:
                            TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                      ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: _openBankOnboardingDialog,
                          icon: const Icon(Icons.account_balance, size: 16),
                          label: Text(
                            acct == null || acct.bankAccountLast4 == '0000'
                                ? 'Connect Bank Account'
                                : 'Update Bank',
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: _openUpiDialog,
                          icon: const Icon(Icons.qr_code, size: 16),
                          label: const Text('Add / Update UPI'),
                        ),
                        if (acct != null &&
                            acct.upiSupportedForRoute &&
                            acct.upiVerificationStatus == 'verified')
                          TextButton(
                            onPressed: _syncing
                                ? null
                                : () => _changePreferredMethod(
                                      acct.preferredPayoutMethod == 'upi'
                                          ? 'bank_account'
                                          : 'upi',
                                    ),
                            child: const Text('Change Payment Method'),
                          ),
                        if (acct != null)
                          TextButton(
                            onPressed: _syncing ? null : _refreshPayoutStatus,
                            child: Text(_syncing ? 'Refreshing...' : 'Refresh Status'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _MetricCard(
                    label: "Today's Earnings",
                    value: ServicePricingItem.formatInr(todayEarnings),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MetricCard(
                    label: 'Total Earnings',
                    value: ServicePricingItem.formatInr(totalEarnings),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _MetricCard(
                    label: 'Pending Payments',
                    value: ServicePricingItem.formatInr(pendingPayout),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MetricCard(
                    label: 'Payment Processing',
                    value: ServicePricingItem.formatInr(processingPayout),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _MetricCard(
                    label: 'Successfully Received',
                    value: ServicePricingItem.formatInr(receivedPayout),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MetricCard(
                    label: 'Payment Failed',
                    value: ServicePricingItem.formatInr(failedPayout),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Text(
              'Daily Settlements',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: AppColors.navy900,
              ),
            ),
            const SizedBox(height: 8),
            if (widget.settlements.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(14),
                  child: Text(
                    'No daily payouts generated yet.',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
                  ),
                ),
              )
            else
              for (final s in widget.settlements)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              s.settlementDate,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                            StatusPill(
                              label: _simpleTransferStatus(s.settlementStatus),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Completed Trips: ${s.totalCompletedBookings} · Trip Total: ${ServicePricingItem.formatInr(s.totalCollectedFarePaise)}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        Text(
                          'Your Earnings: ${ServicePricingItem.formatInr(s.driverSharePaise)} · Received: ${ServicePricingItem.formatInr(s.transferredPaise)}',
                          style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                              color: AppColors.navy900),
                        ),
                        if (acct != null && acct.bankAccountLast4 != '0000')
                          Text(
                            'Destination: Bank Account ****${acct.bankAccountLast4}',
                            style: const TextStyle(
                                fontSize: 11.5, color: AppColors.textMuted),
                          ),
                      ],
                    ),
                  ),
                ),
            const SizedBox(height: 16),
            const Text(
              'Payment History',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: AppColors.navy900,
              ),
            ),
            const SizedBox(height: 8),
            if (widget.earnings.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(14),
                  child: Text(
                    'Complete a trip to view your earnings and payment history here.',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
                  ),
                ),
              )
            else
              for (final e in widget.earnings)
                Builder(
                  builder: (_) {
                    final trf = widget.transfers
                        .where((t) => t.bookingId == e.bookingId)
                        .firstOrNull;
                    final displayStatus = _simpleTransferStatus(
                      trf?.settlementStatus == 'settled'
                          ? 'settled'
                          : (trf?.transferStatus ?? e.payoutStatus),
                    );
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Your Earnings: ${ServicePricingItem.formatInr(e.netDriverEarningPaise)}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.navy900,
                                  ),
                                ),
                                StatusPill(label: displayStatus),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Trip Fare: ${ServicePricingItem.formatInr(e.grossServiceAmountPaise)} (${e.paymentMethod == 'cash' ? 'Cash Collected' : 'Online Payment'})',
                              style: const TextStyle(
                                  fontSize: 12, color: AppColors.textMuted),
                            ),
                            if (acct != null && acct.bankAccountLast4 != '0000')
                              Text(
                                'Destination: Bank ****${acct.bankAccountLast4}',
                                style: const TextStyle(
                                    fontSize: 11.5, color: AppColors.textMuted),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
          ],
        ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style:
                    const TextStyle(color: AppColors.textMuted, fontSize: 12.5)),
            const SizedBox(height: 6),
            Text(
              value,
              style: const TextStyle(
                color: AppColors.navy900,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DriverSetupPrompt extends StatefulWidget {
  const _DriverSetupPrompt({
    required this.profile,
    required this.onCompleted,
    required this.onSignedOut,
  });

  final UserProfile profile;
  final void Function(DriverProfile created) onCompleted;
  final VoidCallback onSignedOut;

  @override
  State<_DriverSetupPrompt> createState() => _DriverSetupPromptState();
}

class _DriverSetupPromptState extends State<_DriverSetupPrompt> {
  final _formKey = GlobalKey<FormState>();
  final _cityCtrl = TextEditingController();
  final _plateCtrl = TextEditingController();
  String _vehicleType = 'Flatbed Tow Truck';
  String _capacity = 'Up to 4.5 Tons (SUV / Pickup)';
  bool _saving = false;

  @override
  void dispose() {
    _cityCtrl.dispose();
    _plateCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      final created = await SupabaseService.instance.registerDriverVehicle(
        userId: widget.profile.id,
        city: _cityCtrl.text,
        vehicleType: _vehicleType,
        vehiclePlate: _plateCtrl.text,
        vehicleCapacity: _capacity,
      );
      if (mounted) widget.onCompleted(created);
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(SupabaseService.instance.friendlyError(err))),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surfaceBg,
      appBar: AppBar(
        title: const Text('Complete Driver Setup'),
        actions: [
          IconButton(
            onPressed: () async {
              await SupabaseService.instance.signOut();
              if (mounted) widget.onSignedOut();
            },
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Submit Vehicle Details for Approval',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _cityCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Operating City *'),
                      validator: (v) =>
                          (v == null || v.trim().length < 2) ? 'Enter city' : null,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _vehicleType,
                      decoration:
                          const InputDecoration(labelText: 'Vehicle Type *'),
                      items: const [
                        DropdownMenuItem(
                            value: 'Flatbed Tow Truck',
                            child: Text('Flatbed Tow Truck')),
                        DropdownMenuItem(
                            value: 'Wheel-Lift Tow Truck',
                            child: Text('Wheel-Lift Tow Truck')),
                        DropdownMenuItem(
                            value: 'Heavy Winch Recovery',
                            child: Text('Heavy Winch Recovery')),
                        DropdownMenuItem(
                            value: 'Roadside Service Van',
                            child: Text('Roadside Service Van')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _vehicleType = v);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _plateCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Vehicle Plate *'),
                      validator: (v) => (v == null || v.trim().length < 4)
                          ? 'Enter valid plate'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _capacity,
                      decoration:
                          const InputDecoration(labelText: 'Capacity *'),
                      items: const [
                        DropdownMenuItem(
                          value: 'Up to 2.5 Tons (Sedan / Hatchback)',
                          child: Text('Up to 2.5 Tons (Sedan / Hatchback)'),
                        ),
                        DropdownMenuItem(
                          value: 'Up to 4.5 Tons (SUV / Pickup)',
                          child: Text('Up to 4.5 Tons (SUV / Pickup)'),
                        ),
                        DropdownMenuItem(
                          value: 'Up to 8.0 Tons (Heavy Recovery)',
                          child: Text('Up to 8.0 Tons (Heavy Recovery)'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _capacity = v);
                      },
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: _saving ? null : _submit,
                      child: Text(_saving ? 'Submitting...' : 'Submit for Approval'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
