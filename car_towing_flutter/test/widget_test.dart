import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:car_towing_flutter/core/app_theme.dart';
import 'package:car_towing_flutter/screens/auth_screen.dart';

void main() {
  testWidgets('AuthScreen renders role switcher and sign-in fields', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.buildLightTheme(),
        home: AuthScreen(onAuthenticated: (_) {}),
      ),
    );

    expect(find.text('CAR TOWING APP'), findsOneWidget);
    expect(find.text('Customer'), findsOneWidget);
    expect(find.text('Driver'), findsOneWidget);
    expect(find.text('Admin'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);
  });
}
