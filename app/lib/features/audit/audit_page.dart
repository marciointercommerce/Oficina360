import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../core/session.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';

const _tables = {
  'companies': 'Dados da oficina',
  'company_settings': 'Configurações',
  'subscriptions': 'Assinatura',
  'company_module_overrides': 'Módulo',
  'roles': 'Perfil de acesso',
  'role_permissions': 'Permissão do perfil',
  'company_members': 'Usuário',
  'member_permissions': 'Exceção individual',
  'invitations': 'Convite',
  'employees': 'Colaborador',
  'customers': 'Cliente',
  'vehicles': 'Veículo',
  'catalog_items': 'Item do catálogo',
  'catalog_contributions': 'Sugestão ao catálogo mestre',
  'service_orders': 'OS',
  'service_order_items': 'Item da OS',
  'service_checks': 'Conferência',
  'service_order_photos': 'Foto da OS',
};
const _actions = {'insert': 'criado', 'update': 'alterado', 'delete': 'excluído'};

class AuditPage extends StatefulWidget {
  const AuditPage({super.key});
  @override
  State<AuditPage> createState() => _AuditPageState();
}

class _AuditPageState extends State<AuditPage> {
  final _rows = <Json>[];
  Map<String, String> _names = {};
  bool _more = true;

  Future<void> _next(CompanyAccess c) async {
    final page = await context.read<Api>().audit(c.id, before: _rows.lastOrNull?['id'] as int?);
    _rows.addAll(page);
    _more = page.length == 50;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SessionController>(), c = s.company;
    if (c == null) return const SizedBox.shrink();
    return AsyncView<void>(
      load: () async {
        if (c.can('users.view')) {
          final m = await context.read<Api>().members(c.id);
          _names = {
            for (final x in m)
              x['user_id'] as String: (x['full_name'] as String? ?? '').isEmpty
                  ? x['email'] as String
                  : x['full_name'] as String,
          };
        }
        await _next(c);
      },
      builder: (context, _, _) => PageFrame(
        title: 'Auditoria',
        subtitle: 'Registro permanente de alterações. Não pode ser editado nem apagado pelo sistema.',
        children: [
          if (_rows.isEmpty) const Text('Nenhuma alteração registrada.'),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final r in _rows)
                  ExpansionTile(
                    shape: const Border(),
                    title: Text('${_tables[r['table_name']] ?? r['table_name']}: ${_actions[r['action']]}'),
                    subtitle: Text(
                      '${formatDateTime(DateTime.parse(r['occurred_at'] as String))} · ${_who(r['actor_id'] as String?, s)}',
                      style: const TextStyle(color: AppColors.muted),
                    ),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    children: _changes(r),
                  ),
              ],
            ),
          ),
          if (_more)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: OutlinedButton(
                onPressed: () async {
                  await runAction(context, () => _next(c));
                  if (mounted) setState(() {});
                },
                child: const Text('Carregar mais'),
              ),
            ),
        ],
      ),
    );
  }

  String _who(String? id, SessionController s) {
    if (id == null) return 'Sistema';
    if (id == s.data?.userId) return 'Você';
    return _names[id] ?? 'Administração da plataforma ou ex-usuário';
  }

  List<Widget> _changes(Json r) {
    final o = r['old_data'] as Json? ?? {}, n = r['new_data'] as Json? ?? {};
    return [
      for (final k in {...o.keys, ...n.keys})
        if (o[k] != null || n[k] != null)
          SelectableText(
            r['action'] == 'update' ? '$k: ${o[k] ?? '(vazio)'} → ${n[k] ?? '(vazio)'}' : '$k: ${n[k] ?? o[k]}',
            style: const TextStyle(fontSize: 13),
          ),
    ];
  }
}
