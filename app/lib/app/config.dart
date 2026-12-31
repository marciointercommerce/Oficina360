/// Configuração de compilação, passada com --dart-define-from-file.
/// Somente a URL e a chave PÚBLICA entram no aplicativo. A chave
/// service_role/secret nunca pode ser usada aqui.
abstract final class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  static String? get problem {
    if (supabaseUrl.isEmpty || supabaseKey.isEmpty) {
      return 'SUPABASE_URL e SUPABASE_PUBLISHABLE_KEY não foram definidos na compilação. '
          'Consulte docs/INSTALLATION.md.';
    }
    if (supabaseKey.startsWith('sb_secret_')) {
      return 'A chave configurada é secreta e não pode ser usada no aplicativo.';
    }
    return null;
  }
}
