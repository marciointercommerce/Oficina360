import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../core/session.dart';
import '../../core/validators.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import 'invite_link.dart';
import 'member_dialog.dart';

class UsersPage extends StatelessWidget {
  const UsersPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.watch<SessionController>().company;
    if (c == null) return const SizedBox.shrink();
    final api = context.read<Api>();
    return AsyncView<(List<Json>, List<Json>, List<Json>)>(
      load: () => (api.members(c.id), api.pendingInvitations(c.id), api.roles(c.id)).wait,
      builder: (context, d, reload) {
        final (members, invites, roles) = d;
        final roleName = {for (final r in roles) r['id']: r['name'] as String};
        return PageFrame(
          title: 'Usuários',
          subtitle: 'Quem acessa o sistema desta oficina e o que pode fazer.',
          action: c.can('users.create')
              ? FilledButton.icon(
                  icon: const Icon(Icons.person_add_alt),
                  label: const Text('Convidar'),
                  onPressed: () async {
                    final r = await showDialog<(String, String)>(
                      context: context,
                      builder: (_) => _InviteDialog(company: c, roles: roles),
                    );
                    if (r == null) return;
                    await reload();
                    if (context.mounted) await showInviteLink(context, r.$1, r.$2);
                  },
                )
              : null,
          children: [
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final m in members)
                    ListTile(
                      title: Text(
                        (m['full_name'] as String?)?.isNotEmpty ?? false
                            ? m['full_name'] as String
                            : m['email'] as String,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text('${m['email']} · ${m['role_name']}'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          m['status'] == 'active'
                              ? const StatusTag('Ativo', color: AppColors.ok)
                              : const StatusTag('Suspenso', color: AppColors.danger),
                          if (c.can('users.edit') && m['id'] != c.memberId && (c.isOwner || m['is_owner'] != true))
                            IconButton(
                              tooltip: 'Alterar acesso',
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: () async {
                                await showDialog<void>(
                                  context: context,
                                  builder: (_) => MemberDialog(company: c, member: m, roles: roles),
                                );
                                await reload();
                              },
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (invites.isNotEmpty) ...[
              const SizedBox(height: 32),
              Text('Convites pendentes', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              Card(
                child: Column(
                  children: [
                    for (final i in invites)
                      ListTile(
                        title: Text(i['email'] as String),
                        subtitle: Text(
                          '${roleName[i['role_id']] ?? ''} · vence em ${formatDate(DateTime.parse(i['expires_at'] as String))}',
                        ),
                        trailing: c.can('users.create')
                            ? TextButton(
                                onPressed: () async {
                                  final yes = await confirm(
                                    context,
                                    'Cancelar convite?',
                                    'O link enviado para ${i['email']} deixará de funcionar.',
                                    'Cancelar convite',
                                  );
                                  if (!yes || !context.mounted) return;
                                  await runAction(
                                    context,
                                    () => api.revokeInvitation(i['id'] as String),
                                    success: 'Convite cancelado.',
                                  );
                                  await reload();
                                },
                                child: const Text('Cancelar'),
                              )
                            : null,
                      ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _InviteDialog extends StatefulWidget {
  const _InviteDialog({required this.company, required this.roles});
  final CompanyAccess company;
  final List<Json> roles;
  @override
  State<_InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<_InviteDialog> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  String? _role;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    late String token;
    final ok = await runAction(context, () async {
      token = await context.read<Api>().createInvitation(widget.company.id, _email.text, _role!);
    });
    if (ok && mounted) Navigator.pop(context, (_email.text.trim().toLowerCase(), token));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Convidar usuário'),
    content: SizedBox(
      width: 420,
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            TextFormField(
              controller: _email,
              decoration: const InputDecoration(labelText: 'E-mail'),
              keyboardType: TextInputType.emailAddress,
              validator: Validators.email,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Perfil de acesso'),
              items: [
                for (final r in widget.roles)
                  if (widget.company.isOwner || r['is_owner'] != true)
                    DropdownMenuItem(value: r['id'] as String, child: Text(r['name'] as String)),
              ],
              onChanged: (v) => _role = v,
              validator: (v) => v == null ? 'Escolha um perfil.' : null,
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
      BusyButton(label: 'Criar convite', onPressed: _submit),
    ],
  );
}
