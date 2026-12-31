import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Converte falhas técnicas em mensagens claras, sem expor detalhes internos.
String friendlyError(Object e) {
  // Cargas em paralelo: mostra a primeira falha real.
  if (e is ParallelWaitError) {
    final first = switch (e.errors) {
      (final AsyncError? a, final AsyncError? b) => a ?? b,
      (final AsyncError? a, final AsyncError? b, final AsyncError? c) => a ?? b ?? c,
      _ => null,
    };
    if (first != null) return friendlyError(first.error);
  }
  if (e is AuthException) {
    return switch (e.code) {
      'invalid_credentials' => 'E-mail ou senha incorretos.',
      'email_not_confirmed' => 'Confirme seu e-mail pelo link que enviamos antes de entrar.',
      'user_already_exists' || 'email_exists' => 'Já existe uma conta com este e-mail.',
      'weak_password' => 'Senha fraca. Use ao menos 10 caracteres, com letras e números.',
      'same_password' => 'A nova senha precisa ser diferente da atual.',
      'over_email_send_rate_limit' || 'over_request_rate_limit' => 'Muitas tentativas. Aguarde alguns minutos.',
      'reauthentication_needed' => 'Por segurança, saia e entre novamente antes de trocar a senha.',
      _ when e is AuthRetryableFetchException => _offline,
      _ => 'Não foi possível concluir o acesso. Tente novamente.',
    };
  }
  if (e is PostgrestException) {
    // P0001 = regra de negócio escrita por nós, já em português.
    if (e.code == 'P0001') return e.message;
    if (e.code == '42501') {
      return e.hint == 'privilege_escalation' ? e.message : 'Você não tem permissão para esta ação.';
    }
    if (e.code == 'PGRST116') return 'Este registro mudou ou não existe mais. Recarregue a página.';
    if (e.code == '23505') return 'Já existe um cadastro com esses dados (documento, placa ou código).';
    if (e.code == '23503') return 'Este registro tem histórico vinculado e não pode ser excluído. Arquive-o.';
    if (e.code == '23514') return 'Algum campo tem um valor inválido. Revise e tente novamente.';
    if (e.code == 'PGRST301' || e.code == 'PGRST303') return 'Sua sessão expirou. Entre novamente.';
    return 'O servidor não conseguiu concluir a operação. Tente novamente.';
  }
  if (e is StorageException) return 'Não foi possível enviar ou abrir a foto. Verifique o tamanho e o espaço do plano.';
  return _offline;
}

const _offline = 'Sem conexão com o servidor. Verifique sua internet e tente novamente.';
