import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../core/supabase_config.dart';
import '../models/app_models.dart';
import '../services/app_update_service.dart';
import '../services/native_bridge.dart';
import '../services/realtime_service.dart';
import '../services/supabase_service.dart';
import '../widgets/brand_widgets.dart';
import '../widgets/update_dialog.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.profile,
    this.driverProfile,
    this.payoutAccount,
    this.kycVerification,
    this.pendingBalancePaise,
    this.paidBalancePaise,
    this.onManagePaymentAccount,
    required this.onProfileUpdated,
    required this.onSignedOut,
  });

  final UserProfile profile;
  final DriverProfile? driverProfile;
  final DriverPayoutAccount? payoutAccount;
  final DriverKycVerification? kycVerification;
  final int? pendingBalancePaise;
  final int? paidBalancePaise;
  final VoidCallback? onManagePaymentAccount;
  final void Function(UserProfile updated) onProfileUpdated;
  final VoidCallback onSignedOut;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _saving = false;
  bool _checkingUpdate = false;
  String _versionLabel =
      '${SupabaseAppConfig.appVersion} (${SupabaseAppConfig.appBuildNumber})';

  @override
  void initState() {
    super.initState();
    _loadInstalledVersion();
  }

  Future<void> _loadInstalledVersion() async {
    final info = await NativeBridge.getInstalledAppVersion();
    if (!mounted) return;
    setState(() {
      _versionLabel = '${info.versionName} (${info.versionCode})';
    });
  }

  Future<void> _checkUpdatesManually() async {
    setState(() => _checkingUpdate = true);
    try {
      final result =
          await AppUpdateService.instance.checkForUpdate(manual: true);
      if (!mounted) return;
      if (result != null && result.updateAvailable) {
        await AppUpdateDialog.show(context, result: result);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('CAR TOWING APP is up to date (v$_versionLabel).'),
          ),
        );
      }
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(SupabaseService.instance.friendlyError(err))),
      );
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  Future<void> _showEditDialog() async {
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController(text: widget.profile.fullName);
    final phoneCtrl = TextEditingController(text: widget.profile.phone);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Profile'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Full Name *'),
                validator: (v) =>
                    (v == null || v.trim().length < 2) ? 'Min 2 chars' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Mobile Number'),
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
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.of(ctx).pop(true);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      final updated = await SupabaseService.instance.updateSelfProfile(
        userId: widget.profile.id,
        fullName: nameCtrl.text,
        phone: phoneCtrl.text,
      );
      if (!mounted) return;
      widget.onProfileUpdated(updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile updated.')),
      );
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(SupabaseService.instance.friendlyError(err))),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _logout() async {
    await SupabaseService.instance.signOut();
    if (mounted) widget.onSignedOut();
  }

  @override
  Widget build(BuildContext context) {
    final roleLabel = widget.profile.role == 'admin'
        ? 'Admin'
        : widget.profile.role == 'driver'
            ? 'Driver'
            : 'Customer';

    return Scaffold(
      backgroundColor: AppColors.surfaceBg,
      appBar: AppBar(title: const Text('Profile')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.navy900,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: AppColors.orange500,
                  child: Text(
                    widget.profile.fullName.isNotEmpty
                        ? widget.profile.fullName[0].toUpperCase()
                        : 'U',
                    style: const TextStyle(
                      color: AppColors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 22,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.profile.fullName,
                        style: const TextStyle(
                          color: AppColors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        widget.profile.email.isNotEmpty
                            ? widget.profile.email
                            : widget.profile.phone,
                        style: TextStyle(
                          color: AppColors.white.withValues(alpha: 0.78),
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 8),
                      StatusPill(label: roleLabel),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Account Information',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  _InfoRow(label: 'Full Name', value: widget.profile.fullName),
                  _InfoRow(
                    label: 'Mobile',
                    value: widget.profile.phone.isNotEmpty
                        ? widget.profile.phone
                        : '-',
                  ),
                  _InfoRow(
                    label: 'Email',
                    value: widget.profile.email.isNotEmpty
                        ? widget.profile.email
                        : '-',
                  ),
                  _InfoRow(
                      label: 'Account Status',
                      value: widget.profile.accountStatus),
                  if (widget.driverProfile != null) ...[
                    const Divider(height: 24),
                    const Text(
                      'Driver Vehicle Details',
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    _InfoRow(label: 'City', value: widget.driverProfile!.city),
                    _InfoRow(
                      label: 'Vehicle Type',
                      value: widget.driverProfile!.vehicleType,
                    ),
                    _InfoRow(
                      label: 'Plate No.',
                      value: widget.driverProfile!.vehicleNumber,
                    ),
                    _InfoRow(
                      label: 'Verification',
                      value: widget.driverProfile!.verificationStatus,
                    ),
                  ],
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _showEditDialog,
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: Text(_saving ? 'Saving...' : 'Edit Profile'),
                  ),
                ],
              ),
            ),
          ),
          if (widget.driverProfile != null) ...[
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Payment & Bank Details',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                        StatusPill(
                          label: (widget.payoutAccount?.payoutsEnabled ?? false)
                              ? 'Verified'
                              : 'Pending',
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _InfoRow(
                      label: 'Identity Verification',
                      value: widget.kycVerification?.verificationStatus ==
                              'verified'
                          ? 'Verified (Aadhaar KYC)'
                          : widget.kycVerification?.verificationStatus ??
                              'Not Started',
                    ),
                    _InfoRow(
                      label: 'Primary Bank Account',
                      value: widget.payoutAccount != null &&
                              widget.payoutAccount!.bankAccountLast4 != '0000'
                          ? '****${widget.payoutAccount!.bankAccountLast4} (${widget.payoutAccount!.ifscCode}) • ${widget.payoutAccount!.bankVerificationStatus}'
                          : 'Not Added',
                    ),
                    if (widget.payoutAccount?.upiSupportedForRoute == true &&
                        widget.payoutAccount?.upiId != null)
                      _InfoRow(
                        label: 'UPI ID',
                        value:
                            '${widget.payoutAccount!.upiId} (${widget.payoutAccount!.upiVerificationStatus})',
                      ),
                    _InfoRow(
                      label: 'Preferred Method',
                      value: widget.payoutAccount?.preferredPayoutMethod ==
                                  'upi' &&
                              (widget.payoutAccount?.upiSupportedForRoute ??
                                  false)
                          ? 'UPI ID'
                          : 'Bank Account',
                    ),
                    if (widget.pendingBalancePaise != null)
                      _InfoRow(
                        label: 'Pending Balance',
                        value: ServicePricingItem.formatInr(
                            widget.pendingBalancePaise!),
                      ),
                    if (widget.paidBalancePaise != null)
                      _InfoRow(
                        label: 'Paid Balance',
                        value: ServicePricingItem.formatInr(
                            widget.paidBalancePaise!),
                      ),
                    if (widget.onManagePaymentAccount != null) ...[
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: widget.onManagePaymentAccount,
                        icon: const Icon(Icons.account_balance_wallet_outlined,
                            size: 18),
                        label: const Text('Manage Payment & Bank Details'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'App Sync & Release Info',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  _InfoRow(
                    label: 'Live Data Sync',
                    value: RealtimeSyncService.instance.isConnected
                        ? 'Realtime WebSocket Active'
                        : 'Auto Polling Active',
                  ),
                  _InfoRow(label: 'Installed Version', value: _versionLabel),
                  const _InfoRow(
                    label: 'Updates',
                    value: 'Dynamic Catalog & Remote App Updates',
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _checkingUpdate ? null : _checkUpdatesManually,
                    icon: const Icon(Icons.system_update_alt_rounded, size: 18),
                    label: Text(
                      _checkingUpdate
                          ? 'Checking for Updates...'
                          : 'Check for App Updates',
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.navy900),
            onPressed: _logout,
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Sign Out'),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
