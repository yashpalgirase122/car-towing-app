import 'dart:async';
import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../models/app_models.dart';
import '../services/push_notification_service.dart';
import '../services/realtime_service.dart';
import '../services/supabase_service.dart';
import '../widgets/brand_widgets.dart';
import 'book_towing_screen.dart';
import 'my_bookings_screen.dart';
import 'profile_screen.dart';

class CustomerDashboardScreen extends StatefulWidget {
  const CustomerDashboardScreen({
    super.key,
    required this.profile,
    required this.onProfileUpdated,
    required this.onSignedOut,
  });

  final UserProfile profile;
  final void Function(UserProfile updated) onProfileUpdated;
  final VoidCallback onSignedOut;

  @override
  State<CustomerDashboardScreen> createState() =>
      _CustomerDashboardScreenState();
}

class _CustomerDashboardScreenState extends State<CustomerDashboardScreen>
    with WidgetsBindingObserver {
  int _tabIndex = 0;
  bool _loading = true;
  String? _error;
  List<TowingServiceItem> _services = const [];
  List<ServicePricingItem> _pricing = const [];
  PlatformSettingsConfig _settings = PlatformSettingsConfig.defaults();
  PaymentCapabilities? _capabilities;
  List<BookingRecord> _bookings = const [];
  String _selectedServiceForBooking = 'Car Towing';

  StreamSubscription<RealtimeSyncEvent>? _rtSub;
  StreamSubscription<BookingNotificationPayload>? _pushOpenSub;
  StreamSubscription<BookingNotificationPayload>? _pushFgSub;
  Timer? _pollTimer;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadData();
    _rtSub = RealtimeSyncService.instance.events.listen((evt) {
      if (!mounted) return;
      if (evt.table == 'bookings' ||
          evt.table == 'services' ||
          evt.table == 'service_pricing' ||
          evt.table == 'platform_settings') {
        _scheduleSilentRefresh();
      }
    });
    _pushOpenSub = PushNotificationService.instance.openedStream
        .listen(_handlePushAssignment);
    _pushFgSub = PushNotificationService.instance.foregroundStream
        .listen(_handlePushAssignment);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pending =
          PushNotificationService.instance.consumePendingNotification();
      if (pending != null && mounted) {
        _handlePushAssignment(pending);
      }
    });
    _pollTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) _loadData(silent: true);
    });
  }

  Future<void> _handlePushAssignment(BookingNotificationPayload payload) async {
    if (!mounted) return;
    await _loadData(silent: true);
    if (!mounted) return;
    if (payload.eventType == 'driver_assigned') {
      setState(() => _tabIndex = 2);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            payload.body ??
                'Driver ${payload.driverName ?? ''} accepted booking ${payload.bookingCode ?? ''}.',
          ),
        ),
      );
    }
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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadData(silent: true);
    }
  }

  void _scheduleSilentRefresh() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted) _loadData(silent: true);
    });
  }

  Future<void> _loadData({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final results = await Future.wait([
        SupabaseService.instance.fetchServices(),
        SupabaseService.instance.fetchActiveServicePricing(),
        SupabaseService.instance.fetchPlatformSettings(),
        SupabaseService.instance.fetchCustomerBookings(widget.profile.id),
        SupabaseService.instance.fetchPaymentCapabilities(),
      ]);
      if (!mounted) return;
      final services = results[0] as List<TowingServiceItem>;
      final activeServices = services.where((s) => s.isActive).toList();
      setState(() {
        _services = activeServices;
        _pricing = results[1] as List<ServicePricingItem>;
        _settings = results[2] as PlatformSettingsConfig;
        _bookings = results[3] as List<BookingRecord>;
        _capabilities = results[4] as PaymentCapabilities;
        if (activeServices.isNotEmpty &&
            !activeServices
                .any((s) => s.serviceName == _selectedServiceForBooking)) {
          _selectedServiceForBooking = activeServices.first.serviceName;
        }
        _error = null;
        _loading = false;
      });
    } catch (err) {
      if (!mounted) return;
      if (!silent) {
        setState(() {
          _error = SupabaseService.instance.friendlyError(err);
          _loading = false;
        });
      }
    }
  }

  void _openBookForService(String serviceName) {
    setState(() {
      _selectedServiceForBooking = serviceName;
      _tabIndex = 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _CustomerHomeBody(
        profile: widget.profile,
        loading: _loading,
        error: _error,
        services: _services,
        pricing: _pricing,
        settings: _settings,
        bookings: _bookings,
        onRefresh: () => _loadData(),
        onEmergencyTow: () => _openBookForService(
          _services.isNotEmpty ? _services.first.serviceName : 'Car Towing',
        ),
        onSelectService: _openBookForService,
        onOpenBookings: () => setState(() => _tabIndex = 2),
      ),
      BookTowingScreen(
        customerId: widget.profile.id,
        customerEmail: widget.profile.email,
        customerPhone: widget.profile.phone,
        services: _services,
        pricing: _pricing,
        settings: _settings,
        paymentCapabilities: _capabilities,
        initialService: _selectedServiceForBooking,
        onBookingCreated: () async {
          await _loadData();
          if (mounted) setState(() => _tabIndex = 2);
        },
      ),
      MyBookingsScreen(
        loading: _loading,
        bookings: _bookings,
        onRefresh: () => _loadData(),
        onCancelPending: (bookingId) async {
          await SupabaseService.instance.cancelPendingBooking(bookingId);
          await _loadData();
        },
      ),
      ProfileScreen(
        profile: widget.profile,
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
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded, color: AppColors.orange500),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.add_circle_outline),
            selectedIcon:
                Icon(Icons.add_circle_rounded, color: AppColors.orange500),
            label: 'Book',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon:
                Icon(Icons.receipt_long_rounded, color: AppColors.orange500),
            label: 'My Bookings',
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

class _CustomerHomeBody extends StatelessWidget {
  const _CustomerHomeBody({
    required this.profile,
    required this.loading,
    required this.error,
    required this.services,
    required this.pricing,
    required this.settings,
    required this.bookings,
    required this.onRefresh,
    required this.onEmergencyTow,
    required this.onSelectService,
    required this.onOpenBookings,
  });

  final UserProfile profile;
  final bool loading;
  final String? error;
  final List<TowingServiceItem> services;
  final List<ServicePricingItem> pricing;
  final PlatformSettingsConfig settings;
  final List<BookingRecord> bookings;
  final Future<void> Function() onRefresh;
  final VoidCallback onEmergencyTow;
  final void Function(String serviceName) onSelectService;
  final VoidCallback onOpenBookings;

  String? _startingRateLabel(String serviceId) {
    final matches =
        pricing.where((p) => p.serviceId == serviceId && p.isActive).toList();
    if (matches.isEmpty) return null;
    matches.sort((a, b) => a.baseFarePaise.compareTo(b.baseFarePaise));
    final lowest = matches.first;
    if (matches.length > 1) {
      return 'From ${ServicePricingItem.formatInr(lowest.baseFarePaise)} (by vehicle type)';
    }
    return 'Fixed Price: ${ServicePricingItem.formatInr(lowest.baseFarePaise)}';
  }

  @override
  Widget build(BuildContext context) {
    final activeBooking = bookings.where((b) {
      return b.status == 'Pending' ||
          b.status == 'Accepted' ||
          b.status == 'In Progress';
    }).firstOrNull;

    return Scaffold(
      backgroundColor: AppColors.surfaceBg,
      body: RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(18, 48, 18, 22),
              decoration: const BoxDecoration(
                color: AppColors.navy900,
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(26)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const BrandLogoBadge(size: 42),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'CAR TOWING APP',
                              style: TextStyle(
                                color: AppColors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              'Your Roadside Rescue Partner',
                              style: TextStyle(
                                color: Color(0xB8FFFFFF),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppColors.white.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          'LIVE',
                          style: TextStyle(
                            color: AppColors.orange500,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Hello, ${profile.fullName}',
                    style: const TextStyle(
                      color: AppColors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Roadside assistance & towing across Mumbai City and Navi Mumbai.',
                    style: TextStyle(color: Color(0xCCFFFFFF), fontSize: 13.5),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: onEmergencyTow,
                    icon: const Icon(Icons.local_shipping_outlined),
                    label: const Text('Request Emergency Towing'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (error != null) ...[
                    PendingFeatureBanner(
                      title: 'Connection Notice',
                      message: error!,
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (activeBooking != null) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Active Request ${activeBooking.displayCode}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                  ),
                                ),
                                StatusPill(label: activeBooking.status),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '${activeBooking.service} • ${activeBooking.carModel}',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${activeBooking.pickupLocation} → ${activeBooking.dropLocation}',
                              style: const TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 12.5,
                              ),
                            ),
                            if (activeBooking.driverName != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                'Assigned: ${activeBooking.driverName} (${activeBooking.driverVehicle ?? ''})',
                                style: const TextStyle(
                                  color: AppColors.successText,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                            const SizedBox(height: 10),
                            OutlinedButton(
                              onPressed: onOpenBookings,
                              child: const Text('Track in My Bookings'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                  ],
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.sync_rounded,
                          color: AppColors.successText,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            settings.cashEnabled
                                ? 'Live catalog synced (${settings.currency}) • Cash payment enabled • Pickup strictly Mumbai & Navi Mumbai.'
                                : 'Live catalog synced (${settings.currency}) • Online checkout paused pending release enablement.',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textMuted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Live Towing Services',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppColors.navy900,
                        ),
                      ),
                      Text(
                        '${services.length} active',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textMuted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (loading && services.isEmpty)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: CircularProgressIndicator(),
                      ),
                    )
                  else if (services.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(18),
                        child: Text(
                          'No active services found right now. Pull down to refresh.',
                        ),
                      ),
                    )
                  else
                    for (final svc in services) ...[
                      Card(
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          leading: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: AppColors.orangeSoft,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.build_circle_outlined,
                              color: AppColors.orange500,
                            ),
                          ),
                          title: Text(
                            svc.serviceName,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  svc.description,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _startingRateLabel(svc.id) ??
                                      'ETA ${svc.etaLabel}',
                                  style: const TextStyle(
                                    color: AppColors.orange600,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => onSelectService(svc.serviceName),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
