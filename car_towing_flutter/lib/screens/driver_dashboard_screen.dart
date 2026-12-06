import 'dart:async';
import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../models/app_models.dart';
import '../services/location_service.dart';
import '../services/native_bridge.dart';
import '../services/realtime_service.dart';
import '../services/supabase_service.dart';
import '../widgets/brand_widgets.dart';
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

  LatLngPoint? _currentGps;
  String? _gpsStatusMsg;

  bool _loading = true;
  bool _toggling = false;
  bool _updatingJob = false;

  StreamSubscription<RealtimeSyncEvent>? _rtSub;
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
          evt.table == 'driver_earnings') {
        _scheduleSilentRefresh();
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
    _pollTimer?.cancel();
    _debounce?.cancel();
    super.dispose();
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
                    _MetricCard(
                      label: 'Net Partner Earnings (75% Share)',
                      value: ServicePricingItem.formatInr(netEarnedPaise),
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
                                  '${activeJob.service} • ${activeJob.carModel}'),
                              const SizedBox(height: 4),
                              Text(
                                '${activeJob.pickupLocation} → ${activeJob.dropLocation}',
                                style: const TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 12.5,
                                ),
                              ),
                              if (activeJob.quote != null) ...[
                                const SizedBox(height: 6),
                                Text(
                                  'Fare: ${ServicePricingItem.formatInr(activeJob.quote!.totalAmountPaise)} (${activeJob.quote!.paymentMethod.toUpperCase()})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.navy900,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 12),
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
      ProfileScreen(
        profile: widget.profile,
        driverProfile: drv,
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
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person_rounded, color: AppColors.orange500),
            label: 'Profile',
          ),
        ],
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
