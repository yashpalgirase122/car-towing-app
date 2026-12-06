import 'package:flutter/material.dart';

import '../core/app_theme.dart';

class BrandLogoBadge extends StatelessWidget {
  const BrandLogoBadge({super.key, this.size = 54});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.white.withValues(alpha: 0.18)),
      ),
      child: Icon(
        Icons.car_repair_rounded,
        color: AppColors.orange500,
        size: size * 0.56,
      ),
    );
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final lower = label.toLowerCase();
    Color bg = AppColors.infoBg;
    Color fg = AppColors.infoText;
    if (lower.contains('completed') ||
        lower.contains('approved') ||
        lower == 'active' ||
        lower == 'online') {
      bg = AppColors.successBg;
      fg = AppColors.successText;
    } else if (lower.contains('pending')) {
      bg = AppColors.warningBg;
      fg = AppColors.warningText;
    } else if (lower.contains('cancel') ||
        lower.contains('reject') ||
        lower.contains('suspend') ||
        lower == 'offline') {
      bg = AppColors.dangerBg;
      fg = AppColors.dangerText;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class PendingFeatureBanner extends StatelessWidget {
  const PendingFeatureBanner({
    super.key,
    required this.title,
    required this.message,
  });

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.orangeSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.orange500.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded, color: AppColors.orange600, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: AppColors.navy900,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  message,
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
