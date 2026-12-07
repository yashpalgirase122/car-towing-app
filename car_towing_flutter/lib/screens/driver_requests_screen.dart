import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../models/app_models.dart';
import '../services/supabase_service.dart';
import '../widgets/brand_widgets.dart';
import '../widgets/customer_bill_sheet.dart';

class DriverRequestsScreen extends StatefulWidget {
  const DriverRequestsScreen({
    super.key,
    required this.driver,
    required this.loading,
    required this.requests,
    required this.onRefresh,
    required this.onAccepted,
  });

  final DriverProfile driver;
  final bool loading;
  final List<BookingRecord> requests;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onAccepted;

  @override
  State<DriverRequestsScreen> createState() => _DriverRequestsScreenState();
}

class _DriverRequestsScreenState extends State<DriverRequestsScreen> {
  String? _busyBookingId;

  Future<void> _accept(String bookingId) async {
    setState(() => _busyBookingId = bookingId);
    try {
      await SupabaseService.instance.acceptBooking(bookingId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Booking accepted.')),
      );
      await widget.onAccepted();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(SupabaseService.instance.friendlyError(err))),
      );
    } finally {
      if (mounted) setState(() => _busyBookingId = null);
    }
  }

  Future<void> _reject(String bookingId) async {
    final reasonCtrl = TextEditingController();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reject Request'),
        content: TextField(
          controller: reasonCtrl,
          decoration: const InputDecoration(
            labelText: 'Reason (optional)',
            hintText: 'e.g. Too far from current route',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Confirm Reject'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() => _busyBookingId = bookingId);
    try {
      await SupabaseService.instance.rejectBooking(
        bookingId,
        reasonCtrl.text.trim().isEmpty ? null : reasonCtrl.text.trim(),
      );
      await widget.onRefresh();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(SupabaseService.instance.friendlyError(err))),
      );
    } finally {
      if (mounted) setState(() => _busyBookingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final blockedReason = !widget.driver.isApproved
        ? 'Your driver profile is awaiting administrator approval.'
        : !widget.driver.isOnline
            ? 'Switch to Online on the Driver Dashboard to view and accept requests.'
            : null;

    return Scaffold(
      backgroundColor: AppColors.surfaceBg,
      appBar: AppBar(title: const Text('Driver Booking Requests')),
      body: RefreshIndicator(
        onRefresh: widget.onRefresh,
        child: blockedReason != null
            ? ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        children: [
                          const Icon(Icons.pause_circle_outline, size: 42, color: AppColors.orange500),
                          const SizedBox(height: 10),
                          Text(
                            blockedReason,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              )
            : widget.loading && widget.requests.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : widget.requests.isEmpty
                    ? ListView(
                        padding: const EdgeInsets.all(16),
                        children: const [
                          Card(
                            child: Padding(
                              padding: EdgeInsets.all(18),
                              child: Text(
                                'No pending booking requests right now.',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ],
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: widget.requests.length,
                        separatorBuilder: (context, index) => const SizedBox(height: 12),
                        itemBuilder: (_, idx) {
                          final req = widget.requests[idx];
                          final isBusy = _busyBookingId == req.id;
                          return Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        '${req.service} • ${req.displayCode}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 15,
                                        ),
                                      ),
                                      StatusPill(label: req.status),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text('${req.vehicleType} • ${req.carModel}'),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Pickup: ${req.pickupLocation}',
                                    style: const TextStyle(
                                      color: AppColors.textMuted,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                  Text(
                                    'Drop: ${req.dropLocation}',
                                    style: const TextStyle(
                                      color: AppColors.textMuted,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                  if (req.displayBillTotalPaise != null ||
                                      req.displayPaymentMethod != null) ...[
                                    const SizedBox(height: 8),
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF6F7FB),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                            color: AppColors.border),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Service Price: ${req.displayServicePricePaise != null ? ServicePricingItem.formatInr(req.displayServicePricePaise!) : '-'} • Total Bill: ${req.displayBillTotalPaise != null ? ServicePricingItem.formatInr(req.displayBillTotalPaise!) : '-'}',
                                            style: const TextStyle(
                                              color: AppColors.navy900,
                                              fontWeight: FontWeight.w800,
                                              fontSize: 12.5,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            'Payment Method: ${req.displayPaymentMethod ?? '-'} • Payment Status: ${req.displayPaymentStatusLabel}',
                                            style: const TextStyle(
                                              color: AppColors.textMuted,
                                              fontWeight: FontWeight.w600,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 10),
                                  OutlinedButton.icon(
                                    onPressed: () =>
                                        CustomerBillSheet.show(context, req),
                                    icon: const Icon(
                                      Icons.receipt_long_outlined,
                                      size: 16,
                                    ),
                                    label: const Text('View Customer Bill'),
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: OutlinedButton(
                                          onPressed: isBusy ? null : () => _reject(req.id),
                                          child: const Text('Reject'),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: FilledButton(
                                          onPressed: isBusy ? null : () => _accept(req.id),
                                          child: Text(isBusy ? 'Wait...' : 'Accept'),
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
    );
  }
}
