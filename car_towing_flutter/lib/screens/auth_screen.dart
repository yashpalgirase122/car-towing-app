import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../models/app_models.dart';
import '../services/supabase_service.dart';
import '../widgets/brand_widgets.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    required this.onAuthenticated,
    this.initialError,
  });

  final void Function(SessionContext context) onAuthenticated;
  final String? initialError;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _fullNameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _plateCtrl = TextEditingController();

  String _selectedRole = 'customer'; // 'customer' | 'driver' | 'admin'
  bool _isSignUp = false;
  bool _obscurePassword = true;
  bool _isBusy = false;
  String _vehicleType = 'Flatbed Tow Truck';
  String _vehicleCapacity = 'Up to 4.5 Tons (SUV / Pickup)';
  bool _driverKycConsent = false;
  String? _errorText;
  String? _infoText;

  @override
  void initState() {
    super.initState();
    _errorText = widget.initialError;
  }

  @override
  void dispose() {
    _fullNameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _cityCtrl.dispose();
    _plateCtrl.dispose();
    super.dispose();
  }

  void _selectRole(String role) {
    setState(() {
      _selectedRole = role;
      if (role == 'admin') {
        _isSignUp = false;
      }
      _errorText = null;
      _infoText = null;
    });
  }

  Future<void> _submit() async {
    setState(() {
      _errorText = null;
      _infoText = null;
    });

    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_isSignUp && _selectedRole == 'driver' && !_driverKycConsent) {
      setState(() {
        _errorText =
            'Please accept the identity & payout verification consent to register as a Driver Partner.';
      });
      return;
    }

    setState(() => _isBusy = true);
    try {
      if (_isSignUp) {
        final result = await SupabaseService.instance.signUpUser(
          fullName: _fullNameCtrl.text,
          phone: _phoneCtrl.text,
          email: _emailCtrl.text,
          password: _passwordCtrl.text,
          role: _selectedRole,
          city: _selectedRole == 'driver' ? _cityCtrl.text : null,
          vehicleType: _selectedRole == 'driver' ? _vehicleType : null,
          vehiclePlate: _selectedRole == 'driver' ? _plateCtrl.text : null,
          vehicleCapacity: _selectedRole == 'driver' ? _vehicleCapacity : null,
          kycConsentAccepted:
              _selectedRole == 'driver' ? _driverKycConsent : false,
        );

        if (!mounted) return;
        if (result.needsEmailConfirmation) {
          setState(() {
            _isSignUp = false;
            _infoText =
                'Account created. Please confirm your email via the link sent to ${_emailCtrl.text.trim()}, then sign in.';
          });
          return;
        }
        if (result.context != null) {
          widget.onAuthenticated(result.context!);
        }
      } else {
        final ctx = await SupabaseService.instance.signInWithRole(
          email: _emailCtrl.text,
          password: _passwordCtrl.text,
          expectedRole: _selectedRole,
        );
        if (!mounted) return;
        widget.onAuthenticated(ctx);
      }
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _errorText = SupabaseService.instance.friendlyError(err);
      });
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final roleTitle = _selectedRole == 'admin'
        ? 'Admin Portal'
        : _selectedRole == 'driver'
            ? 'Driver Partner'
            : 'Customer';

    return Scaffold(
      backgroundColor: AppColors.surfaceBg,
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 26),
                decoration: const BoxDecoration(
                  color: AppColors.navy900,
                  borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
                ),
                child: Column(
                  children: [
                    const BrandLogoBadge(size: 58),
                    const SizedBox(height: 12),
                    const Text(
                      'CAR TOWING APP',
                      style: TextStyle(
                        color: AppColors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Your Roadside Rescue Partner',
                      style: TextStyle(
                        color: AppColors.white.withValues(alpha: 0.78),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      _isSignUp ? 'Create $roleTitle Account' : '$roleTitle Sign In',
                      style: const TextStyle(
                        color: AppColors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: AppColors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: [
                          for (final item in const [
                            ('customer', 'Customer'),
                            ('driver', 'Driver'),
                            ('admin', 'Admin'),
                          ])
                            Expanded(
                              child: GestureDetector(
                                onTap: () => _selectRole(item.$1),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 11),
                                  decoration: BoxDecoration(
                                    color: _selectedRole == item.$1
                                        ? AppColors.navy900
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    item.$2,
                                    style: TextStyle(
                                      color: _selectedRole == item.$1
                                          ? AppColors.white
                                          : AppColors.textMuted,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (_errorText != null) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.dangerBg,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _errorText!,
                          style: const TextStyle(
                            color: AppColors.dangerText,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (_infoText != null) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.successBg,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _infoText!,
                          style: const TextStyle(
                            color: AppColors.successText,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_isSignUp) ...[
                                TextFormField(
                                  controller: _fullNameCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Full Name *',
                                    prefixIcon: Icon(Icons.person_outline),
                                  ),
                                  validator: (v) => (v == null || v.trim().length < 2)
                                      ? 'Enter at least 2 characters'
                                      : null,
                                ),
                                const SizedBox(height: 14),
                                TextFormField(
                                  controller: _phoneCtrl,
                                  keyboardType: TextInputType.phone,
                                  decoration: const InputDecoration(
                                    labelText: 'Mobile Number *',
                                    prefixIcon: Icon(Icons.phone_outlined),
                                  ),
                                  validator: (v) {
                                    final digits = (v ?? '').replaceAll(RegExp(r'\D'), '');
                                    return digits.length < 7
                                        ? 'Enter a valid mobile number'
                                        : null;
                                  },
                                ),
                                const SizedBox(height: 14),
                              ],
                              TextFormField(
                                controller: _emailCtrl,
                                keyboardType: TextInputType.emailAddress,
                                decoration: const InputDecoration(
                                  labelText: 'Email Address *',
                                  prefixIcon: Icon(Icons.email_outlined),
                                ),
                                validator: (v) {
                                  final clean = (v ?? '').trim();
                                  return !clean.contains('@') || !clean.contains('.')
                                      ? 'Enter a valid email address'
                                      : null;
                                },
                              ),
                              const SizedBox(height: 14),
                              TextFormField(
                                controller: _passwordCtrl,
                                obscureText: _obscurePassword,
                                decoration: InputDecoration(
                                  labelText: 'Password *',
                                  prefixIcon: const Icon(Icons.lock_outline),
                                  suffixIcon: IconButton(
                                    onPressed: () => setState(
                                      () => _obscurePassword = !_obscurePassword,
                                    ),
                                    icon: Icon(
                                      _obscurePassword
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                    ),
                                  ),
                                ),
                                validator: (v) => (v == null || v.length < 6)
                                    ? 'Minimum 6 characters required'
                                    : null,
                              ),
                              if (_isSignUp && _selectedRole == 'driver') ...[
                                const SizedBox(height: 14),
                                TextFormField(
                                  controller: _cityCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Operating City *',
                                    prefixIcon: Icon(Icons.location_city_outlined),
                                  ),
                                  validator: (v) => (v == null || v.trim().length < 2)
                                      ? 'Enter your city'
                                      : null,
                                ),
                                const SizedBox(height: 14),
                                DropdownButtonFormField<String>(
                                  initialValue: _vehicleType,
                                  decoration: const InputDecoration(
                                    labelText: 'Tow Vehicle Type *',
                                  ),
                                  items: const [
                                    DropdownMenuItem(value: 'Flatbed Tow Truck', child: Text('Flatbed Tow Truck')),
                                    DropdownMenuItem(value: 'Wheel-Lift Tow Truck', child: Text('Wheel-Lift Tow Truck')),
                                    DropdownMenuItem(value: 'Heavy Winch Recovery', child: Text('Heavy Winch Recovery')),
                                    DropdownMenuItem(value: 'Roadside Service Van', child: Text('Roadside Service Van')),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) setState(() => _vehicleType = v);
                                  },
                                ),
                                const SizedBox(height: 14),
                                TextFormField(
                                  controller: _plateCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Vehicle Registration Number *',
                                    prefixIcon: Icon(Icons.directions_car_outlined),
                                  ),
                                  validator: (v) => (v == null || v.trim().length < 4)
                                      ? 'Enter valid registration plate'
                                      : null,
                                ),
                                const SizedBox(height: 14),
                                DropdownButtonFormField<String>(
                                  initialValue: _vehicleCapacity,
                                  decoration: const InputDecoration(
                                    labelText: 'Vehicle Capacity *',
                                  ),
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
                                    if (v != null) setState(() => _vehicleCapacity = v);
                                  },
                                ),
                                const SizedBox(height: 10),
                                CheckboxListTile(
                                  contentPadding: EdgeInsets.zero,
                                  controlAffinity:
                                      ListTileControlAffinity.leading,
                                  value: _driverKycConsent,
                                  title: const Text(
                                    'I consent to identity verification & bank/UPI payout onboarding for CAR TOWING APP.',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                  onChanged: _isBusy
                                      ? null
                                      : (v) => setState(
                                            () => _driverKycConsent = v == true,
                                          ),
                                ),
                              ],
                              const SizedBox(height: 20),
                              FilledButton(
                                onPressed: _isBusy ? null : _submit,
                                child: Text(
                                  _isBusy
                                      ? 'Please wait...'
                                      : (_isSignUp ? 'Create Account' : 'Sign In'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (_selectedRole != 'admin') ...[
                      const SizedBox(height: 14),
                      TextButton(
                        onPressed: _isBusy
                            ? null
                            : () => setState(() {
                                  _isSignUp = !_isSignUp;
                                  _errorText = null;
                                  _infoText = null;
                                }),
                        child: Text(
                          _isSignUp
                              ? 'Already have an account? Sign In'
                              : 'New here? Create a $roleTitle account',
                          style: const TextStyle(
                            color: AppColors.navy900,
                            fontWeight: FontWeight.w700,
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
    );
  }
}
