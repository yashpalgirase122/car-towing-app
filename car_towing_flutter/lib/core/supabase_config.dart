/// Public Supabase project settings matching `supabase/config.js`.
/// Uses ONLY the public project URL and public publishable/anon key.
/// NEVER embed service_role keys or database secrets here.
class SupabaseAppConfig {
  const SupabaseAppConfig._();

  static const String projectUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://jwkfyahpczauvxofqsoj.supabase.co',
  );

  static const String publicAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'sb_publishable_tQP90EbTAx1jvnzBawHTWQ_CRGdiaw4',
  );

  static bool get isValidPublicConfig =>
      projectUrl.startsWith('https://') &&
      publicAnonKey.isNotEmpty &&
      !publicAnonKey.startsWith('sb_secret_') &&
      !publicAnonKey.toLowerCase().contains('service_role');
}
