import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'errors.dart';

class CompanyAccess {
  CompanyAccess.fromJson(Map<String, dynamic> j)
    : id = j['id'] as String,
      cnpj = j['cnpj'] as String,
      name = j['trade_name'] as String,
      memberId = j['member_id'] as String,
      role = j['role'] as String,
      isOwner = j['is_owner'] as bool,
      access = j['access'] as String,
      plan = j['plan'] as String?,
      subscriptionStatus = j['subscription_status'] as String?,
      trialEndsAt = DateTime.tryParse(j['trial_ends_at'] as String? ?? ''),
      permissions = {...(j['permissions'] as List).cast<String>()};

  final String id, cnpj, name, memberId, role, access;
  final bool isOwner;
  final String? plan, subscriptionStatus;
  final DateTime? trialEndsAt;
  final Set<String> permissions;

  /// Só decide o que MOSTRAR. Quem autoriza é o servidor.
  bool can(String permission) => permissions.contains(permission);
}

class SessionData {
  SessionData.fromJson(Map<String, dynamic> j)
    : userId = j['user_id'] as String,
      fullName = j['full_name'] as String? ?? '',
      platformRole = j['platform_role'] as String?,
      companies = [for (final c in j['companies'] as List) CompanyAccess.fromJson(c as Map<String, dynamic>)];

  final String userId, fullName;
  final String? platformRole;
  final List<CompanyAccess> companies;
}

enum SessionStage { loading, signedOut, recovering, failed, ready }

/// Estado de autenticação e da oficina selecionada.
class SessionController extends ChangeNotifier {
  SessionController(this._client) {
    _sub = _client.auth.onAuthStateChange.listen(
      _onAuth,
      onError: (Object _) {
        if (_client.auth.currentSession == null) _set(SessionStage.signedOut);
      },
    );
  }

  /// Para testes de interface, sem servidor.
  @visibleForTesting
  SessionController.fixed(this._client, this.stage, this.data, this._companyId);

  final SupabaseClient _client;
  StreamSubscription<AuthState>? _sub;
  SessionStage stage = SessionStage.loading;
  SessionData? data;
  String? error;
  String? _companyId;
  String? _loadedUser;

  CompanyAccess? get company {
    final list = data?.companies ?? const [];
    for (final c in list) {
      if (c.id == _companyId) return c;
    }
    return list.length == 1 ? list.first : null;
  }

  bool get isPlatformAdmin => data?.platformRole != null;
  String get email => _client.auth.currentUser?.email ?? '';

  Future<void> _onAuth(AuthState s) async {
    if (s.event == AuthChangeEvent.passwordRecovery) return _set(SessionStage.recovering);
    final user = s.session?.user;
    if (user == null) {
      data = null;
      _loadedUser = null;
      _companyId = null;
      return _set(SessionStage.signedOut);
    }
    if (stage == SessionStage.recovering && s.event != AuthChangeEvent.signedIn) return;
    if (_loadedUser == user.id) return; // renovação de token
    await reload();
  }

  Future<void> reload() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return _set(SessionStage.signedOut);
    if (_loadedUser != uid) {
      data = null;
      _set(SessionStage.loading);
    }
    try {
      final json = await _client.rpc<Map<String, dynamic>>('my_context');
      final prefs = await SharedPreferences.getInstance();
      if (_client.auth.currentUser?.id != uid) return; // trocou de conta durante a carga
      data = SessionData.fromJson(json);
      _loadedUser = uid;
      _companyId ??= prefs.getString('company_$uid');
      error = null;
      _set(SessionStage.ready);
    } catch (e) {
      error = friendlyError(e);
      if (_loadedUser == null) _set(SessionStage.failed);
    }
  }

  Future<void> selectCompany(String? id) async {
    _companyId = id;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    final key = 'company_${data?.userId}';
    await (id == null ? prefs.remove(key) : prefs.setString(key, id));
    if (id != null) await reload();
  }

  Future<void> finishRecovery() async {
    _loadedUser = null;
    stage = SessionStage.loading;
    await reload();
  }

  Future<void> signOut() => _client.auth.signOut(scope: SignOutScope.local);

  void _set(SessionStage s) {
    stage = s;
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
