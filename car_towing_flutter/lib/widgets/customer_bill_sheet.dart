import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../models/app_models.dart';
import 'brand_widgets.dart';

/// Shared read-only Customer Bill sheet used by Customer, Driver, and Admin
/// to display the exact immutable booking price & payment snapshot.
class CustomerBillSheet {
  static Future<void> show(BuildContext context, BookingRecord booking) {
    final servicePrice = booking.displayServicePricePaise;
    final totalBill = booking.displayBillTotalPaise;
    final method = booking.displayPaymentMethod ?? '-';
    final statusLabel = booking.displayPaymentStatusLabel;
    final rawStatus = booking.rawPaymentStatus;

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Customer Bill • ${booking.displayCode}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppColors.navy900,
                    ),
                  ),
                  StatusPill(label: statusLabel),
                ],
              ),
              const SizedBox(height: 12),
              _BillRow(label: 'Service Name', value: booking.service),
              _BillRow(label: 'Vehicle Type', value: booking.vehicleType),
              _BillRow(label: 'Vehicle Model', value: booking.carModel),
              if (booking.estimatedDistance != null &&
                  booking.estimatedDistance!.isNotEmpty)
                _BillRow(
                    label: 'Distance', value: booking.estimatedDistance!),
              const Divider(height: 20),
              _BillRow(
                label: 'Service Price',
                value: servicePrice != null
                    ? ServicePricingItem.formatInr(servicePrice)
                    : 'Not Set',
              ),
              if (booking.quote != null &&
                  booking.quote!.extraDistanceChargePaise > 0)
                _BillRow(
                  label: 'Distance Charges',
                  value: ServicePricingItem.formatInr(
                      booking.quote!.extraDistanceChargePaise),
                ),
              if (booking.quote != null &&
                  booking.quote!.approvedAdditionalChargesPaise > 0)
                _BillRow(
                  label: 'Additional Charges',
                  value: ServicePricingItem.formatInr(
                      booking.quote!.approvedAdditionalChargesPaise),
                ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Total Bill Amount',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.navy900,
                    ),
                  ),
                  Text(
                    totalBill != null
                        ? ServicePricingItem.formatInr(totalBill)
                        : '-',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppColors.orange600,
                    ),
                  ),
                ],
              ),
              const Divider(height: 20),
              _BillRow(label: 'Selected Payment Method', value: method),
              _BillRow(
                label: 'Payment Status',
                value: '$statusLabel ($rawStatus)',
              ),
              const SizedBox(height: 16),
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
}

class _BillRow extends StatelessWidget {
  const _BillRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: AppColors.navy900,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
