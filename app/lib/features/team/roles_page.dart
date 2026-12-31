import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/session.dart';
import '../../core/validators.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';

Set<String> _codes(Json role) => {
  for (final p in role['role_permissions'] as List) (p as Json)['permission_code'] as String,
};

class RolesPage extends StatelessWidget {
  const RolesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.watch<SessionController>().company;
    if (c == null) return const SizedBox.shrink();
    final api = context.read<Api>();
    return AsyncView<(List<Json>, List<Json>)>(
      load: () => (api.roles(c.id), api.permissions()).wait,
      builder: (context, d, reload) {
        final (roles, permissions) = d;
        final visible = {for (final p in permissions) p['code'] as String};
        Future<void> open(Json? role) async {
          await showDialog<void>(
            context: context,
            builder: (_) => _RoleDialog(company: c, role: role, permissions: permissions),
          );
          await reload();
        }

        return PageFrame(
          title: 'Perfis de acesso',
          subtitle: 'As permissões de cada função. Novos módulos aparecem aqui quando forem entregues.',
          action: c.can('roles.edit')
              ? FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('Novo perfil'),
                  onPressed: () => open(null),
                )
              : null,
          children: [
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final r in roles)
                    ListTile(
                      title: Text(r['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(
                        r['is_owner'] == true
                            ? 'Acesso total, não pode ser alterado'
                            : '${_codes(r).intersection(visible).length} de ${visible.length} permissões administrativas',
                      ),
                      trailing: c.can('roles.edit') && r['is_owner'] != true
                          ? IconButton(
                              tooltip: 'Editar perfil',
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: () => open(r),
                            )
                          : null,
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _RoleDialog extends StatefulWidget {
  const _RoleDialog({required this.company, required this.role, required this.permissions});
  final CompanyAccess company;
  final Json? role;
  final List<Json> permissions;
  @override
  State<_RoleDialog> createState() => _RoleDialogState();
}

class _RoleDialogState extends State<_RoleDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.role?['name'] as String?);
  // Inclui permissões de módulos ainda não exibidos, para não perdê-las ao salvar.
  late final Set<String> _selected = widget.role == null ? {} : _codes(widget.role!);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final ok = await runAction(
      context,
      () => context.read<Api>().saveRole(
        widget.company.id,
        widget.role?['id'] as String?,
        _name.text,
        _selected.toList(),
      ),
      success: 'Perfil salvo.',
    );
    if (ok && mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final yes = await confirm(context, 'Excluir perfil?', 'O perfil ${widget.role!['name']} será removido.', 'Excluir');
    if (!yes || !mounted) return;
    final ok = await runAction(
      context,
      () => context.read<Api>().deleteRole(widget.role!['id'] as String),
      success: 'Perfil excluído.',
    );
    if (ok && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.role == null ? 'Novo perfil' : 'Editar perfil'),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 8),
              TextFormField(
                controller: _name,
                maxLength: 60,
                decoration: const InputDecoration(labelText: 'Nome do perfil'),
                validator: Validators.required,
              ),
              for (final p in widget.permissions)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(p['name'] as String),
                  value: _selected.contains(p['code']),
                  onChanged: (v) =>
                      setState(() => v! ? _selected.add(p['code'] as String) : _selected.remove(p['code'])),
                ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      if (widget.role != null) TextButton(onPressed: _delete, child: const Text('Excluir')),
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
      BusyButton(label: 'Salvar', onPressed: _save),
    ],
  );
}
