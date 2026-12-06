import 'dart:async';
import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../models/app_models.dart';
import '../services/realtime_service.dart';
import '../services/supabase_service.dart';
import '../widgets/brand_widgets.dart';
import 'profile_screen.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({
    super.key,
    required this.profile,
    required this.onProfileUpdated,
    required this.onSignedOut,
  });

  final UserProfile profile;
  final void Function(UserProfile updated) onProfileUpdated;
  final VoidCallback onSignedOut;

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen>
    with WidgetsBindingObserver {
  int _tabIndex = 0;
  bool _loading = true;
  String? _error;
  List<UserProfile> _customers = const [];
  List<DriverProfile> _drivers = const [];
  List<TowingServiceItem> _services = const [];
  List<BookingRecord> _bookings = const [];
  PlatformSettingsConfig _settings = PlatformSettingsConfig.defaults();
  List<ServicePricingItem> _pricing = const [];
  bool _pricingSchemaReady = false;

  StreamSubscription<RealtimeSyncEvent>? _rtSub;
  Timer? _pollTimer;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadAdmin();
    _rtSub = RealtimeSyncService.instance.events.listen((_) {
      if (mounted) _scheduleSilentRefresh();
    });
    _pollTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) _loadAdmin(silent: true);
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
      _loadAdmin(silent: true);
    }
  }

  void _scheduleSilentRefresh() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted) _loadAdmin(silent: true);
    });
  }

  Future<void> _loadAdmin({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final data = await SupabaseService.instance.fetchAdminData();
      if (!mounted) return;
      setState(() {
        _customers = data.customers;
        _drivers = data.drivers;
        _services = data.services;
        _bookings = data.bookings;
        _settings = data.platformSettings;
        _pricing = data.servicePricing;
        _pricingSchemaReady = data.pricingSchemaReady;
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

  Future<void> _editPlatformSettings() async {
    final commCtrl =
        TextEditingController(text: _settings.commissionPercent.toString());
    final ttlCtrl =
        TextEditingController(text: _settings.quoteTtlMinutes.toString());
    final noteCtrl = TextEditingController();
    var cashEnabled = _settings.cashEnabled;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Remote Platform Settings'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: commCtrl,
                  keyboardType: TextInputType.number,
                  decoration:
                      const InputDecoration(labelText: 'Commission % (0-100)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: ttlCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: 'Quote TTL Minutes (1-120)'),
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Cash Payment Enabled'),
                  value: cashEnabled,
                  onChanged: (v) => setDialogState(() => cashEnabled = v),
                ),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(labelText: 'Audit Note'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Save Live'),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;

    try {
      final comm = (int.tryParse(commCtrl.text.trim()) ?? 25).clamp(0, 100);
      final ttl = (int.tryParse(ttlCtrl.text.trim()) ?? 15).clamp(1, 120);
      await SupabaseService.instance.adminUpdatePlatformSettings(
        commissionPercent: comm,
        cashEnabled: cashEnabled,
        razorpayEnabled: _settings.razorpayEnabled,
        quoteTtlMinutes: ttl,
        auditNote: noteCtrl.text,
      );
      await _loadAdmin();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Remote settings pushed live.')),
        );
      }
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(SupabaseService.instance.friendlyError(err))),
        );
      }
    }
  }

  Future<void> _editServicePricing(TowingServiceItem svc) async {
    String category = 'car';
    final existing = _pricing
        .where((p) => p.serviceId == svc.id && p.vehicleCategory == category)
        .firstOrNull;
    final baseCtrl = TextEditingController(
      text: ((existing?.baseFarePaise ?? 69900) ~/ 100).toString(),
    );
    final kmCtrl = TextEditingController(
      text: (existing?.includedDistanceKm ?? 5).toString(),
    );
    final extraCtrl = TextEditingController(
      text: ((existing?.extraPerKmPaise ?? 2500) ~/ 100).toString(),
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Update ${svc.serviceName} Rate'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration:
                      const InputDecoration(labelText: 'Vehicle Category'),
                  items: const [
                    DropdownMenuItem(value: 'car', child: Text('Car')),
                    DropdownMenuItem(value: 'suv', child: Text('SUV')),
                    DropdownMenuItem(
                        value: 'commercial', child: Text('Commercial vehicle')),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setDialogState(() {
                      category = v;
                      final match = _pricing
                          .where((p) =>
                              p.serviceId == svc.id && p.vehicleCategory == v)
                          .firstOrNull;
                      if (match != null) {
                        baseCtrl.text = (match.baseFarePaise ~/ 100).toString();
                        kmCtrl.text = match.includedDistanceKm.toString();
                        extraCtrl.text =
                            (match.extraPerKmPaise ~/ 100).toString();
                      }
                    });
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: baseCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Base Fare (₹)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: kmCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Included km'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: extraCtrl,
                  keyboardType: TextInputType.number,
                  decoration:
                      const InputDecoration(labelText: 'Extra per km (₹)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Publish Rate'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;

    try {
      final baseRs = int.tryParse(baseCtrl.text.trim()) ?? 699;
      final km = int.tryParse(kmCtrl.text.trim()) ?? 5;
      final extraRs = int.tryParse(extraCtrl.text.trim()) ?? 25;
      await SupabaseService.instance.adminUpsertServicePricing(
        serviceId: svc.id,
        vehicleCategory: category,
        baseFarePaise: (baseRs * 100).clamp(0, 10000000),
        includedDistanceKm: km.clamp(0, 500),
        extraPerKmPaise: (extraRs * 100).clamp(0, 1000000),
        minimumFarePaise: (baseRs * 100).clamp(0, 10000000),
      );
      await _loadAdmin();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Pricing updated live for all app users.')),
        );
      }
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(SupabaseService.instance.friendlyError(err))),
        );
      }
    }
  }

  Future<void> _addOrEditService([TowingServiceItem? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.serviceName ?? '');
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    final etaCtrl =
        TextEditingController(text: existing?.etaLabel ?? '15-20 min');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add Towing Service' : 'Edit Service'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Service Name *'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: descCtrl,
                decoration: const InputDecoration(labelText: 'Description *'),
                maxLines: 2,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: etaCtrl,
                decoration: const InputDecoration(labelText: 'ETA Label *'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await SupabaseService.instance.adminSaveService(
        id: existing?.id,
        serviceName: nameCtrl.text,
        description: descCtrl.text,
        etaLabel: etaCtrl.text,
        isActive: existing?.isActive ?? true,
      );
      await _loadAdmin();
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(SupabaseService.instance.friendlyError(err))),
        );
      }
    }
  }

  Future<void> _verifyDriver(String driverId, String status) async {
    try {
      await SupabaseService.instance
          .adminSetDriverVerification(driverId, status);
      await _loadAdmin();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(SupabaseService.instance.friendlyError(err))),
      );
    }
  }

  Future<void> _toggleCustomer(String userId, String nextStatus) async {
    try {
      await SupabaseService.instance
          .adminSetAccountStatus(userId, nextStatus);
      await _loadAdmin();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(SupabaseService.instance.friendlyError(err))),
      );
    }
  }

  Future<void> _updateBookingStatus(BookingRecord booking) async {
    const statuses = [
      'Pending',
      'Accepted',
      'Rejected',
      'In Progress',
      'Completed',
      'Cancelled',
    ];
    String chosen = booking.status;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Update ${booking.displayCode}'),
        content: DropdownButtonFormField<String>(
          initialValue: statuses.contains(chosen) ? chosen : 'Pending',
          items: [
            for (final st in statuses)
              DropdownMenuItem(value: st, child: Text(st)),
          ],
          onChanged: (v) {
            if (v != null) chosen = v;
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await SupabaseService.instance
          .adminUpdateBookingStatus(booking.id, chosen);
      await _loadAdmin();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(SupabaseService.instance.friendlyError(err))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pendingCount = _bookings.where((b) => b.status == 'Pending').length;
    final completedCount =
        _bookings.where((b) => b.status == 'Completed').length;

    final pages = [
      Scaffold(
        backgroundColor: AppColors.surfaceBg,
        appBar: AppBar(
          title: const Text('Admin Dashboard'),
          actions: [
            IconButton(onPressed: () => _loadAdmin(), icon: const Icon(Icons.refresh)),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: () => _loadAdmin(),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_error != null) ...[
                PendingFeatureBanner(title: 'Admin Error', message: _error!),
                const SizedBox(height: 12),
              ],
              Row(
                children: [
                  Expanded(
                      child: _AdminKpi(
                          label: 'Customers', value: '${_customers.length}')),
                  const SizedBox(width: 10),
                  Expanded(
                      child: _AdminKpi(
                          label: 'Drivers', value: '${_drivers.length}')),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                      child: _AdminKpi(
                          label: 'Pending Jobs', value: '$pendingCount')),
                  const SizedBox(width: 10),
                  Expanded(
                      child: _AdminKpi(
                          label: 'Completed', value: '$completedCount')),
                ],
              ),
              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Remote Config (Live App Sync)',
                            style: TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 15),
                          ),
                          if (_pricingSchemaReady)
                            TextButton(
                              onPressed: _editPlatformSettings,
                              child: const Text('Edit'),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Commission: ${_settings.commissionPercent}% • Quote TTL: ${_settings.quoteTtlMinutes}m • Cash: ${_settings.cashEnabled ? 'Enabled' : 'Disabled'}',
                        style: const TextStyle(
                            fontSize: 12.5, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Service Catalog & Pricing',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  TextButton.icon(
                    onPressed: () => _addOrEditService(),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_loading && _services.isEmpty)
                const Center(child: CircularProgressIndicator())
              else
                for (final svc in _services) ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(svc.serviceName,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700)),
                            subtitle: Text('ETA: ${svc.etaLabel}'),
                            value: svc.isActive,
                            activeThumbColor: AppColors.orange500,
                            onChanged: (next) async {
                              await SupabaseService.instance
                                  .adminToggleService(svc.id, next);
                              await _loadAdmin();
                            },
                          ),
                          Row(
                            children: [
                              TextButton(
                                onPressed: () => _addOrEditService(svc),
                                child: const Text('Edit Details'),
                              ),
                              if (_pricingSchemaReady)
                                TextButton(
                                  onPressed: () => _editServicePricing(svc),
                                  child: const Text('Update ₹ Rate'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
            ],
          ),
        ),
      ),
      Scaffold(
        backgroundColor: AppColors.surfaceBg,
        appBar: AppBar(title: const Text('All Bookings')),
        body: RefreshIndicator(
          onRefresh: () => _loadAdmin(),
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: _bookings.length,
            separatorBuilder: (context, index) => const SizedBox(height: 10),
            itemBuilder: (_, idx) {
              final b = _bookings[idx];
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${b.displayCode} • ${b.service}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          StatusPill(label: b.status),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                          'Customer: ${b.customerName ?? '-'} (${b.customerPhone ?? '-'})'),
                      Text('Driver: ${b.driverName ?? 'Unassigned'}'),
                      Text(
                        '${b.pickupLocation} → ${b.dropLocation}',
                        style: const TextStyle(
                            color: AppColors.textMuted, fontSize: 12),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: () => _updateBookingStatus(b),
                        child: const Text('Manage Status'),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
      Scaffold(
        backgroundColor: AppColors.surfaceBg,
        appBar: AppBar(title: const Text('Drivers & Customers')),
        body: RefreshIndicator(
          onRefresh: () => _loadAdmin(),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text('Drivers',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              for (final d in _drivers) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              d.fullName ?? 'Driver',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            StatusPill(label: d.verificationStatus),
                          ],
                        ),
                        Text(
                            '${d.vehicleType} • ${d.vehicleNumber} • ${d.city}'),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () =>
                                    _verifyDriver(d.id, 'rejected'),
                                child: const Text('Reject'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: FilledButton(
                                onPressed: () =>
                                    _verifyDriver(d.id, 'approved'),
                                child: const Text('Approve'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              const SizedBox(height: 12),
              const Text('Customers',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              for (final c in _customers) ...[
                Card(
                  child: ListTile(
                    title: Text(c.fullName,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(c.email.isNotEmpty ? c.email : c.phone),
                    trailing: TextButton(
                      onPressed: () => _toggleCustomer(
                        c.id,
                        c.isActive ? 'suspended' : 'active',
                      ),
                      child: Text(c.isActive ? 'Suspend' : 'Activate'),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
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
            icon: Icon(Icons.analytics_outlined),
            selectedIcon:
                Icon(Icons.analytics_rounded, color: AppColors.orange500),
            label: 'Overview',
          ),
          NavigationDestination(
            icon: Icon(Icons.list_alt_outlined),
            selectedIcon:
                Icon(Icons.list_alt_rounded, color: AppColors.orange500),
            label: 'Bookings',
          ),
          NavigationDestination(
            icon: Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people_rounded, color: AppColors.orange500),
            label: 'Users',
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

class _AdminKpi extends StatelessWidget {
  const _AdminKpi({required this.label, required this.value});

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
