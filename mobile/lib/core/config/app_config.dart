abstract final class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const selfHostedApiUrl = String.fromEnvironment('SELF_HOSTED_API_URL');

  static bool get cloudConfigured =>
      supabaseUrl.startsWith('https://') && supabaseAnonKey.isNotEmpty;

  static bool get selfHostedConfigured =>
      selfHostedApiUrl.startsWith('http://') ||
      selfHostedApiUrl.startsWith('https://');
}
