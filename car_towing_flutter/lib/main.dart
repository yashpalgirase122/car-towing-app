import 'package:flutter/material.dart';

import 'core/app_theme.dart';
import 'models/app_models.dart';
import 'screens/admin_dashboard_screen.dart';
import 'screens/auth_screen.dart';
import 'screens/customer_dashboard_screen.dart';
import 'screens/driver_dashboard_screen.dart';
import 'screens/splash_screen.dart';
import 'services/app_update_service.dart';
import 'services/push_notification_service.dart';
import 'widgets/update_dialog.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const CarTowingApp());
}

class CarTowingApp extends StatefulWidget {
  const CarTowingApp({super.key});

  @override
  State<CarTowingApp> createState() => _CarTowingAppState();
}

class _CarTowingAppState extends State<CarTowingApp> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  bool _booting = true;
  bool _updateCheckScheduled = false;
  SessionContext? _session;
  String? _bootError;

  void _triggerStartupUpdateCheck() {
    if (_updateCheckScheduled) return;
    _updateCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final result = await AppUpdateService.instance.checkForUpdate();
      final navContext = _navigatorKey.currentContext;
      if (!mounted || navContext == null || !navContext.mounted || result == null) {
        return;
      }
      if (result.updateAvailable && result.shouldShowPrompt) {
        await AppUpdateDialog.show(navContext, result: result);
      }
    });
  }

  void _handleAuthenticated(SessionContext ctx) {
    setState(() {
      _booting = false;
      _session = ctx;
      _bootError = null;
    });
    PushNotificationService.instance.initializeForSession(
      ctx.profile,
      driver: ctx.driver,
    );
    _triggerStartupUpdateCheck();
  }

  void _handleUnauthenticated([String? error]) {
    PushNotificationService.instance.clearSessionToken();
    setState(() {
      _booting = false;
      _session = null;
      _bootError = error;
    });
    _triggerStartupUpdateCheck();
  }

  void _handleProfileUpdated(UserProfile updated) {
    final current = _session;
    if (current == null) return;
    setState(() {
      _session = SessionContext(profile: updated, driver: current.driver);
    });
  }

  @override
  Widget build(BuildContext context) {
    Widget home;
    if (_booting) {
      home = SplashScreen(
        onAuthenticated: _handleAuthenticated,
        onUnauthenticated: _handleUnauthenticated,
      );
    } else if (_session == null) {
      home = AuthScreen(
        onAuthenticated: _handleAuthenticated,
        initialError: _bootError,
      );
    } else {
      final profile = _session!.profile;
      if (profile.role == 'admin') {
        home = AdminDashboardScreen(
          profile: profile,
          onProfileUpdated: _handleProfileUpdated,
          onSignedOut: _handleUnauthenticated,
        );
      } else if (profile.role == 'driver') {
        home = DriverDashboardScreen(
          profile: profile,
          initialDriver: _session!.driver,
          onProfileUpdated: _handleProfileUpdated,
          onSignedOut: _handleUnauthenticated,
        );
      } else {
        home = CustomerDashboardScreen(
          profile: profile,
          onProfileUpdated: _handleProfileUpdated,
          onSignedOut: _handleUnauthenticated,
        );
      }
    }

    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'CAR TOWING APP',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.buildLightTheme(),
      home: home,
    );
  }
}
