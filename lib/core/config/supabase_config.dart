/// Supabase project configuration.
///
/// The anon/publishable key is safe to ship in client apps when Row Level
/// Security (RLS) is enforced in Supabase. Do NOT put service_role keys here.
abstract final class SupabaseConfig {
  static const String url =
      String.fromEnvironment('SUPABASE_URL', defaultValue: 'https://yknnqfqeindgfwpbracr.supabase.co');

  static const String anonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'sb_publishable_cgGh2V80Px_J8Ph7o6EJJA_9ptyLVGd',
  );

  /// Basic sanity check before attempting initialization.
  static bool get isConfigured =>
      url.startsWith('https://') && anonKey.trim().isNotEmpty;
}