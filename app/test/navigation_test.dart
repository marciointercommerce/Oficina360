import 'package:flutter_test/flutter_test.dart';
import 'package:oficina360/app/router.dart';
import 'package:oficina360/core/session.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

SessionController session(
  SessionStage stage, {
  String? platform,
  String access = 'full',
  List<String> permissions = const [],
  int companies = 1,
}) => SessionController.fixed(
  SupabaseClient('http://localhost', 'chave', authOptions: const AuthClientOptions(autoRefreshToken: false)),
  stage,
  stage != SessionStage.ready
      ? null
      : SessionData.fromJson({
          'user_id': 'u',
          'full_name': 'Ana',
          'platform_role': platform,
          'companies': [
            for (var i = 0; i < companies; i++)
              {
                'id': 'c$i',
                'cnpj': '11222333000181',
                'trade_name': 'Oficina $i',
                'member_id': 'm$i',
                'role': 'Mecânico',
                'is_owner': false,
                'access': access,
                'plan': 'Pro',
                'subscription_status': 'active',
                'trial_ends_at': null,
                'permissions': permissions,
              },
          ],
        }),
  null,
);

void main() {
  test('sem login, páginas internas levam ao login; o convite continua acessível', () {
    final s = session(SessionStage.signedOut);
    expect(resolveRedirect(s, '/usuarios'), '/entrar');
    expect(resolveRedirect(s, '/convite'), isNull);
  });

  test('página sem permissão volta ao início', () {
    expect(resolveRedirect(session(SessionStage.ready), '/usuarios'), '/');
    expect(resolveRedirect(session(SessionStage.ready, permissions: ['users.view']), '/usuarios'), isNull);
    expect(resolveRedirect(session(SessionStage.ready), '/plataforma'), '/');
  });

  test('oficina suspensa só mostra o aviso', () {
    final s = session(SessionStage.ready, access: 'blocked', permissions: ['users.view']);
    expect(resolveRedirect(s, '/usuarios'), '/suspensa');
    expect(resolveRedirect(s, '/suspensa'), isNull);
  });

  test('várias oficinas exigem escolha; administrador central vai para a plataforma', () {
    expect(resolveRedirect(session(SessionStage.ready, companies: 2), '/'), '/escolher-oficina');
    expect(resolveRedirect(session(SessionStage.ready, companies: 0, platform: 'admin'), '/'), '/plataforma');
  });

  test('recuperação de senha prende na troca de senha', () {
    expect(resolveRedirect(session(SessionStage.recovering), '/'), '/nova-senha');
  });
}
