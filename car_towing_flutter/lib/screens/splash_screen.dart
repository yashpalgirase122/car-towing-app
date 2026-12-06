import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../models/app_models.dart';
import '../services/supabase_service.dart';
import '../widgets/brand_widgets.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({
    super.key,
    required this.onAuthenticated,
    required this.onUnauthenticated,
  });

  final void Function(SessionContext context) onAuthenticated;
  final void Function([String? errorMessage]) onUnauthenticated;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    await SupabaseService.instance.initialize();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;

    if (!SupabaseService.instance.isReady) {
      widget.onUnauthenticated('Service temporarily unavailable. Please try again later.');
      return;
    }

    try {
      final ctx = await SupabaseService.instance.restoreSession();
      if (!mounted) return;
      if (ctx != null) {
        widget.onAuthenticated(ctx);
      } else {
        widget.onUnauthenticated();
      }
    } catch (err) {
      if (!mounted) return;
      widget.onUnauthenticated(SupabaseService.instance.friendlyError(err));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.navy950,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const BrandLogoBadge(size: 84),
                const SizedBox(height: 22),
                const Text(
                  'CAR TOWING APP',
                  style: TextStyle(
                    color: AppColors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Your Roadside Rescue Partner',
                  style: TextStyle(
                    color: AppColors.white.withValues(alpha: 0.78),
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 36),
                const SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.8,
                    color: AppColors.orange500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
