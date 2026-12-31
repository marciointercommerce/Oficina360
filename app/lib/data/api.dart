import 'package:supabase_flutter/supabase_flutter.dart';

typedef Json = Map<String, dynamic>;

/// Único ponto que conversa com o servidor. As telas não montam consultas.
class Api {
  Api(this._c);
  final SupabaseClient _c;

  static List<Json> _rows(dynamic v) => (v as List).cast<Json>();

  // --- Conta ---------------------------------------------------------------
  Future<void> signIn(String email, String password) =>
      _c.auth.signInWithPassword(email: email.trim(), password: password);

  /// Verdadeiro quando ainda falta confirmar o e-mail.
  Future<bool> signUp(String name, String email, String password, String redirect) async {
    final r = await _c.auth.signUp(
      email: email.trim(),
      password: password,
      data: {'full_name': name.trim()},
      emailRedirectTo: redirect,
    );
    return r.session == null;
  }

  Future<void> sendRecovery(String email, String redirect) =>
      _c.auth.resetPasswordForEmail(email.trim(), redirectTo: redirect);

  Future<void> changePassword(String password) => _c.auth.updateUser(UserAttributes(password: password));

  Future<void> signOutOthers() => _c.auth.signOut(scope: SignOutScope.others);

  Future<Json> profile() => _c.from('profiles').select('full_name, phone').single();

  Future<void> saveProfile(String userId, String name, String phone) => _c
      .from('profiles')
      .update({'full_name': name.trim(), 'phone': _nullable(phone)})
      .eq('id', userId)
      .select()
      .single();

  // --- Convites ------------------------------------------------------------
  Future<Json?> invitationPreview(String token) async =>
      _rows(await _c.rpc('invitation_preview', params: {'p_token': token})).firstOrNull;

  Future<String> acceptInvitation(String token) => _c.rpc<String>('accept_invitation', params: {'p_token': token});

  Future<String> createInvitation(String company, String email, String role) =>
      _c.rpc<String>('create_invitation', params: {'p_company': company, 'p_email': email, 'p_role': role});

  Future<void> revokeInvitation(String id) => _c.rpc<void>('revoke_invitation', params: {'p_invitation': id});

  Future<List<Json>> pendingInvitations(String company) => _c
      .from('invitations')
      .select('id, email, role_id, expires_at')
      .eq('company_id', company)
      .isFilter('accepted_at', null)
      .isFilter('revoked_at', null)
      .gt('expires_at', DateTime.now().toUtc().toIso8601String())
      .order('created_at', ascending: true);

  // --- Equipe e perfis -----------------------------------------------------
  Future<List<Json>> members(String company) async =>
      _rows(await _c.rpc('list_members', params: {'p_company': company}));

  Future<void> updateMember(String id, String role, String status) =>
      _c.rpc<void>('update_member', params: {'p_member': id, 'p_role': role, 'p_status': status});

  Future<List<Json>> memberExceptions(String member) =>
      _c.from('member_permissions').select('permission_code, granted').eq('member_id', member);

  Future<void> setMemberPermission(String member, String code, bool? granted) =>
      _c.rpc<void>('set_member_permission', params: {'p_member': member, 'p_permission': code, 'p_granted': granted});

  Future<List<Json>> roles(String company) => _c
      .from('roles')
      .select('id, name, is_owner, role_permissions(permission_code)')
      .eq('company_id', company)
      .order('is_owner', ascending: true)
      .order('name', ascending: true);

  Future<void> saveRole(String company, String? role, String name, List<String> permissions) => _c.rpc<void>(
    'save_role',
    params: {'p_company': company, 'p_role': role, 'p_name': name, 'p_permissions': permissions},
  );

  Future<void> deleteRole(String role) => _c.rpc<void>('delete_role', params: {'p_role': role});

  /// Só permissões de módulos já entregues, para não oferecer o que não funciona.
  Future<List<Json>> permissions() => _c
      .from('permissions')
      .select('code, name, modules!inner(name, is_released)')
      .eq('modules.is_released', true)
      .order('sort_order', ascending: true);

  // --- Oficina -------------------------------------------------------------
  Future<Json> company(String id) => _c.from('companies').select().eq('id', id).single();

  Future<void> saveCompany(String id, Map<String, String> fields) => _c
      .from('companies')
      .update({
        for (final e in fields.entries) e.key: e.key == 'responsible_name' ? e.value.trim() : _nullable(e.value),
      })
      .eq('id', id)
      .select('id')
      .single();

  Future<int?> userLimit(String company) async {
    final sub = await _c.from('subscriptions').select('plan_id').eq('company_id', company).single();
    final row = await _c
        .from('plan_limits')
        .select('max_value')
        .eq('plan_id', sub['plan_id'] as String)
        .eq('limit_code', 'users')
        .single();
    return row['max_value'] as int?;
  }

  Future<List<Json>> audit(String company, {int? before}) {
    var q = _c.from('audit_log').select().eq('company_id', company);
    if (before != null) q = q.lt('id', before);
    return q.order('id', ascending: false).limit(50);
  }

  // --- Administração central -----------------------------------------------
  Future<List<Json>> platformCompanies(String search, int offset) async =>
      _rows(await _c.rpc('platform_companies', params: {'p_search': search, 'p_limit': 50, 'p_offset': offset}));

  Future<List<Json>> plans() =>
      _c.from('plans').select('code, name, trial_days').eq('is_active', true).order('sort_order', ascending: true);

  Future<String> createCompany({
    required String cnpj,
    required String legalName,
    required String tradeName,
    required String ownerName,
    required String ownerEmail,
    required String plan,
  }) async =>
      _rows(
            await _c.rpc(
              'platform_create_company',
              params: {
                'p_cnpj': cnpj,
                'p_legal_name': legalName,
                'p_trade_name': tradeName,
                'p_owner_name': ownerName,
                'p_owner_email': ownerEmail,
                'p_plan_code': plan,
              },
            ),
          ).single['invitation_token']
          as String;

  Future<void> setCompanyStatus(String id, String status) =>
      _c.rpc<void>('platform_set_company_status', params: {'p_company': id, 'p_status': status});

  Future<void> setSubscription(String id, String plan, String status, String cycle, DateTime? end) => _c.rpc<void>(
    'platform_set_subscription',
    params: {
      'p_company': id,
      'p_plan_code': plan,
      'p_status': status,
      'p_billing_cycle': cycle,
      'p_trial_ends_at': status == 'trialing' ? end?.toUtc().toIso8601String() : null,
      'p_period_end': status == 'trialing' ? null : end?.toUtc().toIso8601String(),
    },
  );

  static String? _nullable(String v) => v.trim().isEmpty ? null : v.trim();
}
