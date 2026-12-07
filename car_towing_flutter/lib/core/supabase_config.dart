/// Public Supabase project settings matching `supabase/config.js`
/// and public remote app-update configuration URL.
/// Uses ONLY the public project URL and public publishable/anon key.
/// NEVER embed service_role keys or database secrets here.
class SupabaseAppConfig {
  const SupabaseAppConfig._();

  static const String appVersion = String.fromEnvironment(
    'APP_VERSION',
    defaultValue: '1.1.0',
  );
  static const int appBuildNumber = int.fromEnvironment(
    'APP_BUILD_NUMBER',
    defaultValue: 2,
  );

  static const String projectUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://jwkfyahpczauvxofqsoj.supabase.co',
  );

  static const String publicAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'sb_publishable_tQP90EbTAx1jvnzBawHTWQ_CRGdiaw4',
  );

  static const String updateManifestUrl = String.fromEnvironment(
    'APP_UPDATE_URL',
    defaultValue:
        'https://raw.githubusercontent.com/yashpalgirase122/car-towing-app/main/app-update.json',
  );

  static bool get isValidPublicConfig =>
      projectUrl.startsWith('https://') &&
      publicAnonKey.isNotEmpty &&
      !publicAnonKey.startsWith('sb_secret_') &&
      !publicAnonKey.toLowerCase().contains('service_role');
}
