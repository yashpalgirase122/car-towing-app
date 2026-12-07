import 'dart:async';
import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../models/app_models.dart';
import '../services/realtime_service.dart';
import '../services/supabase_service.dart';
import '../widgets/brand_widgets.dart';
import '../widgets/customer_bill_sheet.dart';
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
  List<DriverEarningRecord> _earnings = const [];
  List<PaymentRecord> _payments = const [];
  List<DriverPayoutAccount> _payoutAccounts = const [];
  List<DriverKycVerification> _driverKycs = const [];
  List<RazorpayTransferRecord> _transfers = const [];
  List<DriverDailySettlement> _dailySettlements = const [];
  List<PlatformSettlementRecord> _platformSettlements = const [];
  int? _razorpayBalancePaise;
  String? _razorpayBalanceNote;
  bool _pricingSchemaReady = false;
  bool _routeSchemaReady = false;
  bool _runningFinanceAction = false;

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
        _earnings = data.driverEarnings;
        _payments = data.payments;
        _payoutAccounts = data.payoutAccounts;
        _driverKycs = data.driverKycs;
        _transfers = data.transfers;
        _dailySettlements = data.dailySettlements;
        _platformSettlements = data.platformSettlements;
        _pricingSchemaReady = data.pricingSchemaReady;
        _routeSchemaReady = data.routeSchemaReady;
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
    var razorpayEnabled = _settings.razorpayEnabled;
    var routeEnabled = _settings.razorpayRouteEnabled;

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
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Razorpay Online Payment Enabled'),
                  value: razorpayEnabled,
                  onChanged: (v) => setDialogState(() => razorpayEnabled = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Razorpay Route 75% Split Enabled'),
                  value: routeEnabled,
                  onChanged: (v) => setDialogState(() => routeEnabled = v),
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
    final commText = commCtrl.text.trim();
    final ttlText = ttlCtrl.text.trim();
    final noteText = noteCtrl.text;
    commCtrl.dispose();
    ttlCtrl.dispose();
    noteCtrl.dispose();
    if (saved != true) return;

    try {
      final comm = (int.tryParse(commText) ?? 25).clamp(0, 100);
      final ttl = (int.tryParse(ttlText) ?? 15).clamp(1, 120);
      await SupabaseService.instance.adminUpdatePlatformSettings(
        commissionPercent: comm,
        cashEnabled: cashEnabled,
        razorpayEnabled: razorpayEnabled,
        razorpayRouteEnabled: routeEnabled,
        quoteTtlMinutes: ttl,
        auditNote: noteText,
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
    final isTowing = svc.serviceName.toLowerCase().contains('towing');
    String category = isTowing ? 'hatchback' : 'fixed';
    final existing = _pricing
            .where((p) => p.serviceId == svc.id && p.vehicleCategory == category)
            .firstOrNull ??
        _pricing.where((p) => p.serviceId == svc.id).firstOrNull;
    if (!isTowing && existing != null) {
      category = existing.vehicleCategory;
    }
    final fixedCtrl = TextEditingController(
      text: ((existing?.baseFarePaise ?? (isTowing ? 69900 : 49900)) ~/ 100)
          .toString(),
    );
    var active = existing?.isActive ?? true;

    const towingCategories = [
      ('two_wheeler', 'Two Wheeler'),
      ('three_wheeler', 'Three Wheeler'),
      ('hatchback', 'Hatchback'),
      ('sedan', 'Sedan'),
      ('suv', 'SUV'),
      ('car', 'Car (General)'),
      ('commercial', 'Commercial vehicle'),
    ];
    const nonTowingCategories = [
      ('fixed', 'Fixed Service Price (All Vehicles)'),
      ('car', 'Car (Legacy Compatible)'),
    ];

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Set Price • ${svc.serviceName}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration: InputDecoration(
                    labelText: isTowing ? 'Towing Vehicle Type' : 'Pricing Mode',
                  ),
                  items: [
                    for (final item
                        in (isTowing ? towingCategories : nonTowingCategories))
                      DropdownMenuItem(value: item.$1, child: Text(item.$2)),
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
                        fixedCtrl.text = (match.baseFarePaise ~/ 100).toString();
                        active = match.isActive;
                      } else {
                        fixedCtrl.text = isTowing ? '699' : '499';
                        active = true;
                      }
                    });
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: fixedCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Fixed Service Price (₹) *',
                    hintText: 'e.g. 699',
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Pricing Active'),
                  value: active,
                  onChanged: (v) => setDialogState(() => active = v),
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
              child: const Text('Save Fixed Price'),
            ),
          ],
        ),
      ),
    );
    final priceText = fixedCtrl.text.trim();
    fixedCtrl.dispose();
    if (ok != true) return;

    try {
      final priceRs = int.tryParse(priceText) ?? 0;
      if (priceRs <= 0) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('Service price must be greater than ₹0.')),
          );
        }
        return;
      }
      final paise = (priceRs * 100).clamp(100, 10000000);
      await SupabaseService.instance.adminUpsertServicePricing(
        serviceId: svc.id,
        vehicleCategory: category,
        baseFarePaise: paise,
        includedDistanceKm: 0,
        extraPerKmPaise: 0,
        minimumFarePaise: paise,
        permittedAdditionalCharges: const [],
        active: active,
      );
      await _loadAdmin();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Service price saved live for Customer App.')),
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
      final savedName = nameCtrl.text.trim();
      await _loadAdmin();
      if (mounted && existing == null) {
        final newlyAdded = _services
            .where((s) =>
                s.serviceName.toLowerCase() == savedName.toLowerCase())
            .firstOrNull;
        if (newlyAdded != null) {
          await _editServicePricing(newlyAdded);
        }
      }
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

  Future<void> _runFinanceAction(Future<void> Function() task, String okMsg) async {
    if (_runningFinanceAction) return;
    setState(() => _runningFinanceAction = true);
    try {
      await task();
      await _loadAdmin();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(okMsg)));
      }
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(SupabaseService.instance.friendlyError(err))),
        );
      }
    } finally {
      if (mounted) setState(() => _runningFinanceAction = false);
    }
  }

  Future<void> _initiateRefundDialog(PaymentRecord payment) async {
    final remainingPaise = payment.amountPaise - payment.refundAmountPaise;
    final amountCtrl = TextEditingController(
      text: (remainingPaise ~/ 100).toString(),
    );
    final reasonCtrl = TextEditingController(text: 'customer_requested');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Initiate Razorpay Refund'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Paid: ${ServicePricingItem.formatInr(payment.amountPaise)} • Refunded: ${ServicePricingItem.formatInr(payment.refundAmountPaise)}',
              style: const TextStyle(fontSize: 12.5),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: amountCtrl,
              keyboardType: TextInputType.number,
              decoration:
                  const InputDecoration(labelText: 'Refund Amount (₹)'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(labelText: 'Reason *'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Submit Refund'),
          ),
        ],
      ),
    );
    if (ok != true) {
      amountCtrl.dispose();
      reasonCtrl.dispose();
      return;
    }
    final rs = int.tryParse(amountCtrl.text.trim()) ?? 0;
    final paise = (rs * 100).clamp(100, remainingPaise);
    final reason = reasonCtrl.text.trim().isEmpty
        ? 'admin_refund'
        : reasonCtrl.text.trim();
    amountCtrl.dispose();
    reasonCtrl.dispose();
    await _runFinanceAction(
      () => SupabaseService.instance.adminInitiateRazorpayRefund(
        paymentId: payment.id,
        reason: reason,
        amountPaise: paise,
      ),
      'Refund & proportional Route reversal processed.',
    );
  }

  Future<void> _generateSettlementsPrompt() async {
    final nowIst = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
    final defaultDate =
        '${nowIst.year.toString().padLeft(4, '0')}-${nowIst.month.toString().padLeft(2, '0')}-${nowIst.day.toString().padLeft(2, '0')}';
    final dateCtrl = TextEditingController(text: defaultDate);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Generate Daily Settlements'),
        content: TextField(
          controller: dateCtrl,
          decoration: const InputDecoration(
            labelText: 'Settlement Date (YYYY-MM-DD IST)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Generate Batch'),
          ),
        ],
      ),
    );
    final targetDate = dateCtrl.text.trim();
    dateCtrl.dispose();
    if (ok != true) return;
    await _runFinanceAction(
      () => SupabaseService.instance.adminGenerateDailySettlements(
        targetDate.isEmpty ? null : targetDate,
      ),
      'Daily driver settlement summary generated.',
    );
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
              if (!_pricingSchemaReady) ...[
                const PendingFeatureBanner(
                  title: 'Database Migration Required',
                  message:
                      'Supabase table service_pricing is missing on this project. Run supabase/migrations/202612070001_fixed_service_pricing_and_ui_payment_selection.sql in Supabase SQL Editor to enable live service pricing & Customer Bills.',
                ),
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
                        'Commission: ${_settings.commissionPercent}% • Quote TTL: ${_settings.quoteTtlMinutes}m • Cash: ${_settings.cashEnabled ? 'On' : 'Off'} • Razorpay: ${_settings.razorpayEnabled ? 'On' : 'Off'} • Route Split: ${_settings.razorpayRouteEnabled ? 'On' : 'Off'}',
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
                              if (_pricingSchemaReady) ...[
                                TextButton(
                                  onPressed: () => _editServicePricing(svc),
                                  child: const Text('Update ₹ Price'),
                                ),
                                TextButton(
                                  onPressed: () => _showPricingHistory(svc),
                                  child: const Text('History'),
                                ),
                              ],
                            ],
                          ),
                          for (final rate in _pricing
                              .where((p) => p.serviceId == svc.id))
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${rate.categoryLabel} (v${rate.versionNumber}): Fixed ${ServicePricingItem.formatInr(rate.baseFarePaise)}',
                                      style: const TextStyle(
                                          fontSize: 11.5,
                                          color: AppColors.textMuted),
                                    ),
                                  ),
                                  Switch(
                                    value: rate.isActive,
                                    onChanged: (next) async {
                                      await SupabaseService.instance
                                          .adminSetPricingActive(
                                              rate.id, next);
                                      await _loadAdmin();
                                    },
                                  ),
                                ],
                              ),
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
                      if (b.displayBillTotalPaise != null ||
                          b.displayPaymentMethod != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Vehicle: ${b.vehicleType} • Service Price: ${b.displayServicePricePaise != null ? ServicePricingItem.formatInr(b.displayServicePricePaise!) : '-'} · Total Bill: ${b.displayBillTotalPaise != null ? ServicePricingItem.formatInr(b.displayBillTotalPaise!) : '-'}',
                          style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                              color: AppColors.navy900),
                        ),
                        Text(
                          'Payment Method: ${b.displayPaymentMethod ?? '-'} • Status: ${b.displayPaymentStatusLabel} (${b.rawPaymentStatus})',
                          style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textMuted),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => _updateBookingStatus(b),
                              child: const Text('Manage Status'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () =>
                                  CustomerBillSheet.show(context, b),
                              icon: const Icon(
                                Icons.receipt_long_outlined,
                                size: 16,
                              ),
                              label: const Text('View Bill'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
      _buildFinanceTab(),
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
            icon: Icon(Icons.account_balance_outlined),
            selectedIcon:
                Icon(Icons.account_balance_rounded, color: AppColors.orange500),
            label: 'Finance',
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

  void _showPricingHistory(TowingServiceItem svc) {
    final versions =
        _pricing.where((p) => p.serviceId == svc.id).toList();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Pricing History • ${svc.serviceName}',
                style: const TextStyle(
                    fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              if (versions.isEmpty)
                const Text('No pricing versions configured yet.')
              else
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: versions.length,
                    itemBuilder: (_, idx) {
                      final v = versions[idx];
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${v.categoryLabel} • Version v${v.versionNumber}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          'Base ${ServicePricingItem.formatInr(v.baseFarePaise)} (${v.includedDistanceKm}km) + ${ServicePricingItem.formatInr(v.extraPerKmPaise)}/km · Min ${ServicePricingItem.formatInr(v.minimumFarePaise)} · Addons ${v.permittedAdditionalCharges.length}',
                        ),
                        trailing: StatusPill(
                          label: v.isActive ? 'Active' : 'Archived',
                        ),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFinanceTab() {
    final capturedOnlinePayments =
        _payments.where((p) => p.paymentMethod == 'razorpay' && p.paymentStatus == 'captured').toList();
    final onlineCollectedPaise =
        capturedOnlinePayments.fold<int>(0, (sum, p) => sum + p.amountPaise);
    final cashCollectedPaise = _payments
        .where((p) => p.paymentMethod == 'cash' && p.paymentStatus == 'cash_collected')
        .fold<int>(0, (sum, p) => sum + p.amountPaise);
    final totalCollectedPaise = onlineCollectedPaise + cashCollectedPaise;

    final validEarnings =
        _earnings.where((e) => e.earningStatus != 'voided').toList();
    final totalCommPaise =
        validEarnings.fold<int>(0, (sum, e) => sum + e.commissionAmountPaise);
    final totalDriverSharePaise =
        validEarnings.fold<int>(0, (sum, e) => sum + e.netDriverEarningPaise);
    final totalGatewayFeesPaise =
        _payments.fold<int>(0, (sum, p) => sum + p.gatewayFeePaise);
    final totalGatewayTaxPaise =
        _payments.fold<int>(0, (sum, p) => sum + p.gatewayTaxPaise);
    final platformSettledPaise = _platformSettlements
        .where((s) => s.settlementStatus == 'processed')
        .fold<int>(0, (sum, s) => sum + s.amountPaise);
    final platformPendingPaise = _platformSettlements
        .where((s) => s.settlementStatus == 'created')
        .fold<int>(0, (sum, s) => sum + s.amountPaise);

    String driverNameFor(String driverId) {
      return _drivers.where((d) => d.id == driverId).firstOrNull?.fullName ??
          driverId.substring(0, driverId.length >= 8 ? 8 : driverId.length);
    }

    return Scaffold(
      backgroundColor: AppColors.surfaceBg,
      appBar: AppBar(
        title: const Text('Finance & Settlements'),
        actions: [
          IconButton(
            onPressed: () => _loadAdmin(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _loadAdmin(),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (!_routeSchemaReady)
              const PendingFeatureBanner(
                title: 'Route Settlement Schema Pending',
                message:
                    'Apply migrations 202612060001 and 202612060002 to enable KYC tracking, Route transfers, platform settlements, and daily settlement batches.',
              ),
            Row(
              children: [
                Expanded(
                  child: _AdminKpi(
                    label: 'Total Collections',
                    value: ServicePricingItem.formatInr(totalCollectedPaise),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _AdminKpi(
                    label: '25% Commission Earned',
                    value: ServicePricingItem.formatInr(totalCommPaise),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _AdminKpi(
                    label: 'Online / Cash Split',
                    value:
                        '${ServicePricingItem.formatInr(onlineCollectedPaise)} / ${ServicePricingItem.formatInr(cashCollectedPaise)}',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _AdminKpi(
                    label: 'Driver Share (75%)',
                    value: ServicePricingItem.formatInr(totalDriverSharePaise),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _AdminKpi(
                    label: 'Settled to Platform Bank',
                    value: ServicePricingItem.formatInr(platformSettledPaise),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _AdminKpi(
                    label: 'Pending Platform Sett.',
                    value: ServicePricingItem.formatInr(platformPendingPaise),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _AdminKpi(
                    label: 'Razorpay Balance',
                    value: _razorpayBalancePaise != null
                        ? ServicePricingItem.formatInr(_razorpayBalancePaise!)
                        : 'Sync Required',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _AdminKpi(
                    label: 'Gateway Fee / Tax',
                    value:
                        '${ServicePricingItem.formatInr(totalGatewayFeesPaise)} + ${ServicePricingItem.formatInr(totalGatewayTaxPaise)}',
                  ),
                ),
              ],
            ),
            if (_razorpayBalanceNote != null &&
                _razorpayBalanceNote!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                _razorpayBalanceNote!,
                style:
                    const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed:
                      _runningFinanceAction ? null : _generateSettlementsPrompt,
                  icon: const Icon(Icons.summarize_outlined, size: 18),
                  label: const Text('Generate Daily Driver Settlements'),
                ),
                OutlinedButton.icon(
                  onPressed: _runningFinanceAction
                      ? null
                      : () => _runFinanceAction(() async {
                            final res = await SupabaseService.instance
                                .adminSyncPlatformSettlements();
                            if (mounted) {
                              setState(() {
                                _razorpayBalancePaise = res.balancePaise;
                                _razorpayBalanceNote = res.reason;
                                _platformSettlements = res.settlements;
                              });
                            }
                          }, 'Synced Razorpay balance & platform settlements.'),
                  icon: const Icon(Icons.account_balance_outlined, size: 18),
                  label: const Text('Sync Platform Settlements'),
                ),
              ],
            ),
            const SizedBox(height: 18),
            const Text('Platform Bank Settlement History (25% Commission)',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            if (_platformSettlements.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    'No synced platform bank settlements yet. Tap "Sync Platform Settlements" once Razorpay Test/Live API keys are active.',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                  ),
                ),
              )
            else
              for (final ps in _platformSettlements)
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    title: Text(
                      '${ServicePricingItem.formatInr(ps.amountPaise)} • ${ps.razorpaySettlementId}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      'Fees ${ServicePricingItem.formatInr(ps.feesPaise)} · Tax ${ServicePricingItem.formatInr(ps.taxPaise)} · UTR: ${ps.utr ?? 'Pending'}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: StatusPill(label: ps.settlementStatus),
                  ),
                ),
            const SizedBox(height: 16),
            const Text('Driver Onboarding & Payout Readiness',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            for (final d in _drivers)
              Builder(
                builder: (_) {
                  final acct = _payoutAccounts
                      .where((a) => a.driverId == d.id)
                      .firstOrNull;
                  final kyc = _driverKycs
                      .where((k) => k.driverId == d.id)
                      .firstOrNull;
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                d.fullName ?? 'Driver',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800),
                              ),
                              StatusPill(
                                label: 'Approval: ${d.verificationStatus}',
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Identity KYC: ${kyc?.verificationStatus ?? 'not_started'} · Bank: ${acct != null && acct.bankAccountLast4 != '0000' ? '****${acct.bankAccountLast4} (${acct.bankVerificationStatus})' : 'not_submitted'}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          Text(
                            'UPI: ${acct?.upiId ?? 'None'} (${acct?.upiVerificationStatus ?? 'not_submitted'}) · Preferred: ${acct?.preferredPayoutMethod ?? 'bank_account'}',
                            style: const TextStyle(
                                fontSize: 12, color: AppColors.textMuted),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  'Linked Account: ${acct?.kycStatus ?? 'not_submitted'} (${acct?.razorpayLinkedAccountId ?? 'Pending'})',
                                  style: const TextStyle(
                                      fontSize: 11.5, color: AppColors.navy900),
                                ),
                              ),
                              if (acct?.razorpayLinkedAccountId != null)
                                TextButton(
                                  onPressed: _runningFinanceAction
                                      ? null
                                      : () => _runFinanceAction(
                                            () => SupabaseService.instance
                                                .syncDriverLinkedAccount(d.id),
                                            'Synced Linked Account status.',
                                          ),
                                  child: const Text('Sync'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            const SizedBox(height: 16),
            const Text('Daily Driver Settlement Reports',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            if (_dailySettlements.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('No settlement batches generated yet.',
                      style: TextStyle(color: AppColors.textMuted)),
                ),
              )
            else
              for (final s in _dailySettlements)
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    title: Text(
                      '${driverNameFor(s.driverId)} • ${s.settlementDate}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${s.totalCompletedBookings} jobs · Comm ${ServicePricingItem.formatInr(s.platformCommissionPaise)} · Driver ${ServicePricingItem.formatInr(s.driverSharePaise)} · Transferred ${ServicePricingItem.formatInr(s.transferredPaise)} · Pending ${ServicePricingItem.formatInr(s.pendingSettlementPaise)}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: StatusPill(label: s.settlementStatus),
                  ),
                ),
            const SizedBox(height: 16),
            const Text('Driver-Wise 75% Transfers',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            for (final t in _transfers)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text(
                    '${driverNameFor(t.driverId)} • ${ServicePricingItem.formatInr(t.transferAmountPaise)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'Transfer: ${t.transferStatus} / ${t.settlementStatus} ${t.razorpayTransferId ?? ''} ${t.failureReason ?? ''}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: (t.transferStatus == 'failed' ||
                          t.transferStatus == 'pending')
                      ? TextButton(
                          onPressed: _runningFinanceAction
                              ? null
                              : () => _runFinanceAction(
                                    () => SupabaseService.instance
                                        .adminExecuteRouteTransfer(t.bookingId),
                                    'Route transfer executed.',
                                  ),
                          child: const Text('Retry'),
                        )
                      : StatusPill(label: t.settlementStatus),
                ),
              ),
            const SizedBox(height: 16),
            const Text('Transactions, Reconciliations & Refunds',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            for (final p in _payments)
              Builder(
                builder: (_) {
                  final linkedQuote = p.bookingId != null
                      ? _bookings
                          .where((b) => b.id == p.bookingId)
                          .firstOrNull
                          ?.quote
                      : null;
                  final splitPct = linkedQuote?.commissionPercentSnapshot ?? 25;
                  final commAmt = linkedQuote?.platformCommissionPaise ??
                      ((p.amountPaise * splitPct) ~/ 100);
                  final drvAmt =
                      linkedQuote?.driverSharePaise ?? (p.amountPaise - commAmt);
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${p.paymentMethod == 'razorpay' ? 'ONLINE' : 'CASH'} • ${ServicePricingItem.formatInr(p.amountPaise)}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800),
                              ),
                              StatusPill(label: p.paymentStatus),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Commission ($splitPct%): ${ServicePricingItem.formatInr(commAmt)} • Driver Share (${100 - splitPct}%): ${ServicePricingItem.formatInr(drvAmt)}',
                            style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.navy900),
                          ),
                          if (p.razorpayPaymentId != null)
                            Text('Payment ID: ${p.razorpayPaymentId}',
                                style: const TextStyle(fontSize: 12)),
                          if (p.gatewayFeePaise > 0 || p.gatewayTaxPaise > 0)
                            Text(
                              'Gateway Fee: ${ServicePricingItem.formatInr(p.gatewayFeePaise)} • Tax: ${ServicePricingItem.formatInr(p.gatewayTaxPaise)}',
                              style: const TextStyle(
                                  fontSize: 11.5, color: AppColors.textMuted),
                            ),
                          if (p.refundStatus != 'none')
                            Text(
                              'Refund: ${p.refundStatus} (${ServicePricingItem.formatInr(p.refundAmountPaise)}) • Reversal: ${p.transferReversalStatus}',
                              style: const TextStyle(
                                  fontSize: 11.5,
                                  color: AppColors.dangerText,
                                  fontWeight: FontWeight.w700),
                            ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            children: [
                              if (p.paymentMethod == 'cash' &&
                                  p.cashReconciledAt == null &&
                                  p.paymentStatus == 'cash_collected')
                                OutlinedButton(
                                  onPressed: _runningFinanceAction
                                      ? null
                                      : () => _runFinanceAction(
                                            () => SupabaseService.instance
                                                .adminMarkCashReconciled(p.id),
                                            'Cash reconciled.',
                                          ),
                                  child: const Text('Reconcile Cash'),
                                ),
                              if (p.paymentMethod == 'razorpay' &&
                                  p.paymentStatus == 'captured' &&
                                  p.refundAmountPaise < p.amountPaise)
                                OutlinedButton(
                                  onPressed: _runningFinanceAction
                                      ? null
                                      : () => _initiateRefundDialog(p),
                                  child: const Text('Refund / Reverse'),
                                ),
                            ],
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
