/// Validações de formulário. Servem para dar retorno rápido; a regra que vale
/// é sempre a do servidor.
abstract final class Validators {
  static String normalizeCnpj(String v) => v.replaceAll(RegExp(r'[./\s-]'), '').toUpperCase();

  /// Numérico ou alfanumérico (mesmo algoritmo de app.is_valid_cnpj no banco).
  static bool isCnpj(String v) {
    final s = normalizeCnpj(v);
    if (!RegExp(r'^[0-9A-Z]{12}[0-9]{2}$').hasMatch(s) || RegExp(r'^(.)\1{13}$').hasMatch(s)) {
      return false;
    }
    const w = [6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2];
    for (final n in [12, 13]) {
      var sum = 0;
      for (var i = 0; i < n; i++) {
        sum += (s.codeUnitAt(i) - 48) * w[13 - n + i];
      }
      final r = sum % 11;
      if ((r < 2 ? 0 : 11 - r) != s.codeUnitAt(n) - 48) return false;
    }
    return true;
  }

  static String formatCnpj(String v) {
    final s = normalizeCnpj(v);
    if (s.length != 14) return v;
    return '${s.substring(0, 2)}.${s.substring(2, 5)}.${s.substring(5, 8)}/${s.substring(8, 12)}-${s.substring(12)}';
  }

  static String? cnpj(String? v) => isCnpj(v ?? '') ? null : 'Informe um CNPJ válido.';

  static String? email(String? v) =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim()) ? null : 'Informe um e-mail válido.';

  static String? required(String? v) => (v ?? '').trim().length < 2 ? 'Preencha este campo.' : null;

  static String? password(String? v) {
    final s = v ?? '';
    if (s.length < 10 || !s.contains(RegExp('[A-Za-z]')) || !s.contains(RegExp('[0-9]'))) {
      return 'Use ao menos 10 caracteres, com letras e números.';
    }
    return null;
  }
}
