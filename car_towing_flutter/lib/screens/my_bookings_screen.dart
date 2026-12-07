import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../models/app_models.dart';
import '../services/supabase_service.dart';
import '../widgets/brand_widgets.dart';
import '../widgets/customer_bill_sheet.dart';

class MyBookingsScreen extends StatefulWidget {
  const MyBookingsScreen({
    super.key,
    required this.loading,
    required this.bookings,
    required this.onRefresh,
    required this.onCancelPending,
  });

  final bool loading;
  final List<BookingRecord> bookings;
  final Future<void> Function() onRefresh;
  final Future<void> Function(String bookingId) onCancelPending;

  @override
  State<MyBookingsScreen> createState() => _MyBookingsScreenState();
}

class _MyBookingsScreenState extends State<MyBookingsScreen> {
  String? _cancellingId;

  Future<void> _handleCancel(String bookingId) async {
    setState(() => _cancellingId = bookingId);
    try {
      await widget.onCancelPending(bookingId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pending booking cancelled.')),
      );
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(SupabaseService.instance.friendlyError(err))),
      );
    } finally {
      if (mounted) setState(() => _cancellingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surfaceBg,
      appBar: AppBar(
        title: const Text('My Bookings'),
        actions: [
          IconButton(
            onPressed: widget.onRefresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: widget.onRefresh,
        child: widget.loading && widget.bookings.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : widget.bookings.isEmpty
                ? ListView(
                    padding: const EdgeInsets.all(16),
                    children: const [
                      Card(
                        child: Padding(
                          padding: EdgeInsets.all(20),
                          child: Column(
                            children: [
                              Icon(Icons.receipt_long_outlined,
                                  size: 42, color: AppColors.textMuted),
                              SizedBox(height: 10),
                              Text(
                                'No Bookings Yet',
                                style: TextStyle(
                                    fontSize: 16, fontWeight: FontWeight.w700),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'Your towing and roadside bookings will appear here in real time.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: AppColors.textMuted),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: widget.bookings.length,
                    separatorBuilder: (context, index) =>
                        const SizedBox(height: 12),
                    itemBuilder: (_, index) {
                      final b = widget.bookings[index];
                      return Card(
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
                                    '${b.service} • ${b.displayCode}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15,
                                    ),
                                  ),
                                  StatusPill(label: b.status),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '${b.vehicleType} • ${b.carModel}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Pickup: ${b.pickupLocation}',
                                style: const TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 12.5,
                                ),
                              ),
                              Text(
                                'Drop: ${b.dropLocation}',
                                style: const TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 12.5,
                                ),
                              ),
                              if (b.driverName != null) ...[
                                const SizedBox(height: 6),
                                Text(
                                  'Assigned: ${b.driverName} • ${b.driverVehicle ?? ''}',
                                  style: const TextStyle(
                                    color: AppColors.successText,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ],
                              if (b.displayBillTotalPaise != null ||
                                  b.displayPaymentMethod != null) ...[
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Bill: ${b.displayBillTotalPaise != null ? ServicePricingItem.formatInr(b.displayBillTotalPaise!) : '-'} (${b.displayPaymentMethod ?? '-'} • ${b.rawPaymentStatus})',
                                        style: const TextStyle(
                                          color: AppColors.navy900,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () =>
                                          CustomerBillSheet.show(context, b),
                                      child: const Text('View Bill'),
                                    ),
                                  ],
                                ),
                              ] else if (b.estimatedDistance != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  'Distance: ${b.estimatedDistance}',
                                  style: const TextStyle(
                                    color: AppColors.navy900,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                              if (b.history.isNotEmpty) ...[
                                const Divider(height: 16),
                                const Text(
                                  'Live Timeline',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.navy900,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                for (final evt in b.history)
                                  Text(
                                    '• ${evt.newStatus} (${evt.changedByRole ?? 'system'})',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                              ],
                              if (b.status == 'Pending') ...[
                                const SizedBox(height: 12),
                                OutlinedButton(
                                  onPressed: _cancellingId == b.id
                                      ? null
                                      : () => _handleCancel(b.id),
                                  child: Text(
                                    _cancellingId == b.id
                                        ? 'Cancelling...'
                                        : 'Cancel Pending Booking',
                                  ),
                                ),
                              ],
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
