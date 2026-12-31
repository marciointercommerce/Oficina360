import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../core/session.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';

/// Perfil, situação e exceções individuais de uma pessoa.
class MemberDialog extends StatefulWidget {
  const MemberDialog({super.key, required this.company, required this.member, required this.roles});
  final CompanyAccess company;
  final Json member;
  final List<Json> roles;
  @override
  State<MemberDialog> createState() => _MemberDialogState();
}

class _MemberDialogState extends State<MemberDialog> {
  late String _role = widget.member['role_id'] as String;
  late bool _active = widget.member['status'] == 'active';

  String get _id => widget.member['id'] as String;

  Future<void> _save() async {
    final ok = await runAction(
      context,
      () => context.read<Api>().updateMember(_id, _role, _active ? 'active' : 'suspended'),
      success: 'Acesso atualizado.',
    );
    if (ok && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final api = context.read<Api>();
    final target = widget.roles.where((r) => r['id'] == widget.member['role_id']).firstOrNull;
    final byRole = {
      for (final p in (target?['role_permissions'] as List? ?? const [])) (p as Json)['permission_code'] as String,
    };
    return AlertDialog(
      title: Text(widget.member['email'] as String),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _role,
                decoration: const InputDecoration(labelText: 'Perfil de acesso'),
                items: [
                  for (final r in widget.roles)
                    if (widget.company.isOwner || r['is_owner'] != true)
                      DropdownMenuItem(value: r['id'] as String, child: Text(r['name'] as String)),
                ],
                onChanged: (v) => _role = v!,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Acesso ativo'),
                subtitle: const Text('Suspender bloqueia na hora, sem apagar o histórico.'),
                value: _active,
                onChanged: (v) => setState(() => _active = v),
              ),
              if (widget.member['is_owner'] != true) ...[
                const Divider(height: 32),
                Text('Exceções individuais', style: Theme.of(context).textTheme.titleSmall),
                const Text(
                  'Valem na hora e prevalecem sobre o perfil.',
                  style: TextStyle(color: AppColors.muted, fontSize: 13),
                ),
                AsyncView<(List<Json>, List<Json>)>(
                  load: () => (api.permissions(), api.memberExceptions(_id)).wait,
                  builder: (context, d, reload) {
                    final ex = {for (final e in d.$2) e['permission_code'] as String: e['granted'] as bool};
                    return Column(
                      children: [
                        for (final p in d.$1)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(p['name'] as String),
                            trailing: DropdownButton<bool?>(
                              value: ex[p['code']],
                              underline: const SizedBox.shrink(),
                              items: [
                                DropdownMenuItem(
                                  child: Text(byRole.contains(p['code']) ? 'Perfil (permite)' : 'Perfil (não permite)'),
                                ),
                                const DropdownMenuItem(value: true, child: Text('Permitir')),
                                const DropdownMenuItem(value: false, child: Text('Negar')),
                              ],
                              onChanged: (v) async {
                                await runAction(
                                  context,
                                  () => api.setMemberPermission(_id, p['code'] as String, v),
                                  success: 'Exceção salva.',
                                );
                                await reload();
                              },
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fechar')),
        BusyButton(label: 'Salvar acesso', onPressed: _save),
      ],
    );
  }
}
