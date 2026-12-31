import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../core/lists.dart';
import '../../core/session.dart';
import '../../core/validators.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/operation_api.dart';

class EmployeesPage extends StatelessWidget {
  const EmployeesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.watch<SessionController>().company!, api = context.read<OperationApi>();
    return AsyncView<List<Json>>(
      load: () => api.employees(c.id),
      builder: (context, rows, reload) {
        Future<void> open([Json? row]) async {
          final members = c.can('users.view') ? await context.read<Api>().members(c.id) : <Json>[];
          if (!context.mounted) return;
          final taken = {
            for (final r in rows)
              if (r['id'] != row?['id']) r['member_id'],
          };
          final saved = await showDialog<bool>(
            context: context,
            builder: (_) => _EmployeeForm(c.id, row, [
              for (final m in members)
                if (!taken.contains(m['id'])) m,
            ]),
          );
          if (saved ?? false) await reload();
        }

        return PageFrame(
          title: 'Colaboradores',
          subtitle: 'Quem executa os serviços, com ou sem acesso ao sistema.',
          action: c.can('employees.create')
              ? FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('Novo colaborador'),
                  onPressed: () => open(),
                )
              : null,
          children: [
            if (rows.isEmpty) const Text('Nenhum colaborador cadastrado.'),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final r in rows)
                    ListTile(
                      title: Text(r['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(
                        [
                          if ((r['job_title'] as String).isNotEmpty) r['job_title'],
                          r['member_id'] == null ? 'Sem acesso ao sistema' : 'Com acesso ao sistema',
                        ].join(' · '),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          r['is_active'] == true
                              ? const StatusTag('Ativo', color: AppColors.ok)
                              : const StatusTag('Inativo'),
                          if (c.can('employees.edit'))
                            IconButton(
                              tooltip: 'Editar colaborador',
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: () => open(r),
                            ),
                        ],
                      ),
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

class _EmployeeForm extends StatefulWidget {
  const _EmployeeForm(this.company, this.row, this.members);
  final String company;
  final Json? row;
  final List<Json> members;
  @override
  State<_EmployeeForm> createState() => _EmployeeFormState();
}

class _EmployeeFormState extends State<_EmployeeForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.row?['name'] as String?);
  late final _job = TextEditingController(text: widget.row?['job_title'] as String?);
  late final _phone = TextEditingController(text: widget.row?['phone'] as String?);
  late String? _member = widget.row?['member_id'] as String?;
  late bool _active = widget.row?['is_active'] as bool? ?? true;

  @override
  void dispose() {
    for (final c in [_name, _job, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final ok = await runAction(
      context,
      () => context.read<OperationApi>().save('employees', widget.company, widget.row, {
        'name': _name.text.trim(),
        'job_title': _job.text.trim(),
        'phone': _phone.text.trim().isEmpty ? null : _phone.text.trim(),
        'member_id': _member,
        'is_active': _active,
      }),
      success: 'Colaborador salvo.',
    );
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => FormDialog(
    title: widget.row == null ? 'Novo colaborador' : 'Editar colaborador',
    width: 440,
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
      BusyButton(label: 'Salvar colaborador', onPressed: _save),
    ],
    child: Form(
      key: _form,
      child: FieldGrid(columns: 1, [
        (
          1,
          TextFormField(
            controller: _name,
            maxLength: 120,
            decoration: const InputDecoration(labelText: 'Nome', counterText: ''),
            validator: Validators.required,
          ),
        ),
        (
          1,
          TextFormField(
            controller: _job,
            maxLength: 60,
            decoration: const InputDecoration(labelText: 'Função', counterText: ''),
          ),
        ),
        (
          1,
          TextFormField(
            controller: _phone,
            maxLength: 20,
            decoration: const InputDecoration(labelText: 'Telefone', counterText: ''),
          ),
        ),
        if (widget.members.isNotEmpty)
          (
            1,
            DropdownButtonFormField<String?>(
              initialValue: widget.members.any((m) => m['id'] == _member) ? _member : null,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Usuário do sistema'),
              items: [
                const DropdownMenuItem(child: Text('Sem acesso ao sistema')),
                for (final m in widget.members)
                  DropdownMenuItem(value: m['id'] as String, child: Text(m['email'] as String)),
              ],
              onChanged: (v) => _member = v,
            ),
          ),
        (
          1,
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Ativo'),
            subtitle: const Text('Inativos não recebem serviços, mas o histórico fica.'),
            value: _active,
            onChanged: (v) => setState(() => _active = v),
          ),
        ),
      ]),
    ),
  );
}
