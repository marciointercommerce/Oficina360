import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../core/session.dart';
import '../../core/validators.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../dashboard/dashboard_page.dart' show subscriptionLabel;
import '../team/invite_link.dart';

class PlatformPage extends StatefulWidget {
  const PlatformPage({super.key});
  @override
  State<PlatformPage> createState() => _PlatformPageState();
}

class _PlatformPageState extends State<PlatformPage> {
  final _search = TextEditingController();
  String _query = '';
  int _offset = 0;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SessionController>(), api = context.read<Api>();
    final canManage = s.data?.platformRole != 'support';
    return AsyncView<(List<Json>, List<Json>)>(
      key: ValueKey('$_query$_offset'),
      load: () => (api.platformCompanies(_query, _offset), api.plans()).wait,
      builder: (context, d, reload) {
        final (rows, plans) = d;
        final total = rows.firstOrNull?['total'] as int? ?? 0;
        return PageFrame(
          title: 'Oficinas da plataforma',
          subtitle: total == 1 ? '1 oficina' : '$total oficinas',
          action: canManage
              ? FilledButton.icon(
                  icon: const Icon(Icons.add_business_outlined),
                  label: const Text('Cadastrar oficina'),
                  onPressed: () async {
                    final r = await showDialog<(String, String)>(
                      context: context,
                      builder: (_) => _NewCompanyDialog(plans: plans),
                    );
                    if (r == null) return;
                    await reload();
                    if (context.mounted) await showInviteLink(context, r.$1, r.$2);
                  },
                )
              : null,
          children: [
            TextField(
              controller: _search,
              decoration: const InputDecoration(
                labelText: 'Buscar por nome ou CNPJ',
                prefixIcon: Icon(Icons.search),
                helperText: 'Pressione Enter para buscar',
              ),
              onSubmitted: (v) => setState(() {
                _query = v.trim();
                _offset = 0;
              }),
            ),
            const SizedBox(height: 16),
            if (rows.isEmpty)
              Text(_query.isEmpty ? 'Nenhuma oficina cadastrada ainda.' : 'Nenhuma oficina encontrada para "$_query".')
            else
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final r in rows)
                      ListTile(
                        title: Text(r['trade_name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          '${Validators.formatCnpj(r['cnpj'] as String)} · ${r['plan_code']} · '
                          '${subscriptionLabel(r['subscription_status'] as String)} · '
                          '${r['active_users']}${r['max_users'] == null ? '' : ' de ${r['max_users']}'} usuários',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            switch (r['access']) {
                              'full' => const StatusTag('Liberada', color: AppColors.ok),
                              'read_only' => const StatusTag('Somente leitura', color: AppColors.warn),
                              _ => const StatusTag('Suspensa', color: AppColors.danger),
                            },
                            if (canManage)
                              IconButton(
                                tooltip: 'Gerenciar assinatura',
                                icon: const Icon(Icons.tune),
                                onPressed: () async {
                                  await showDialog<void>(
                                    context: context,
                                    builder: (_) => _ManageDialog(row: r, plans: plans),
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
            if (total > 50)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Row(
                  children: [
                    OutlinedButton(
                      onPressed: _offset == 0 ? null : () => setState(() => _offset -= 50),
                      child: const Text('Anteriores'),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton(
                      onPressed: _offset + 50 >= total ? null : () => setState(() => _offset += 50),
                      child: const Text('Próximas'),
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

class _NewCompanyDialog extends StatefulWidget {
  const _NewCompanyDialog({required this.plans});
  final List<Json> plans;
  @override
  State<_NewCompanyDialog> createState() => _NewCompanyDialogState();
}

class _NewCompanyDialogState extends State<_NewCompanyDialog> {
  final _form = GlobalKey<FormState>();
  final _c = List.generate(5, (_) => TextEditingController());
  late String _plan = widget.plans.first['code'] as String;

  @override
  void dispose() {
    for (final c in _c) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    late String token;
    final ok = await runAction(context, () async {
      token = await context.read<Api>().createCompany(
        cnpj: _c[0].text,
        legalName: _c[1].text,
        tradeName: _c[2].text,
        ownerName: _c[3].text,
        ownerEmail: _c[4].text,
        plan: _plan,
      );
    });
    if (ok && mounted) Navigator.pop(context, (_c[4].text.trim().toLowerCase(), token));
  }

  @override
  Widget build(BuildContext context) {
    Widget field(int i, String label, String? Function(String?) validator) => Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextFormField(
        controller: _c[i],
        decoration: InputDecoration(labelText: label),
        validator: validator,
      ),
    );
    return AlertDialog(
      title: const Text('Cadastrar oficina'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 8),
                field(0, 'CNPJ', Validators.cnpj),
                field(1, 'Razão social', Validators.required),
                field(2, 'Nome fantasia', Validators.required),
                field(3, 'Nome do proprietário', Validators.required),
                field(4, 'E-mail do proprietário', Validators.email),
                DropdownButtonFormField<String>(
                  initialValue: _plan,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Plano'),
                  items: [
                    for (final p in widget.plans)
                      DropdownMenuItem(
                        value: p['code'] as String,
                        child: Text('${p['name']} (${p['trial_days']} dias de teste)'),
                      ),
                  ],
                  onChanged: (v) => _plan = v!,
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
        BusyButton(label: 'Cadastrar', onPressed: _submit),
      ],
    );
  }
}

class _ManageDialog extends StatefulWidget {
  const _ManageDialog({required this.row, required this.plans});
  final Json row;
  final List<Json> plans;
  @override
  State<_ManageDialog> createState() => _ManageDialogState();
}

class _ManageDialogState extends State<_ManageDialog> {
  late String _plan = widget.row['plan_code'] as String;
  late String _status = widget.row['subscription_status'] as String;
  late String _cycle = widget.row['billing_cycle'] as String;
  late DateTime? _end = DateTime.tryParse(
    (widget.row[_status == 'trialing' ? 'trial_ends_at' : 'current_period_end'] as String?) ?? '',
  )?.toLocal();

  String get _id => widget.row['id'] as String;

  @override
  Widget build(BuildContext context) {
    final api = context.read<Api>();
    final suspended = widget.row['status'] == 'suspended';
    return AlertDialog(
      title: Text(widget.row['trade_name'] as String),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _plan,
                decoration: const InputDecoration(labelText: 'Plano'),
                items: [
                  for (final p in widget.plans)
                    DropdownMenuItem(value: p['code'] as String, child: Text(p['name'] as String)),
                ],
                onChanged: (v) => _plan = v!,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _status,
                decoration: const InputDecoration(labelText: 'Situação'),
                items: [
                  for (final s in ['trialing', 'active', 'past_due', 'canceled'])
                    DropdownMenuItem(value: s, child: Text(subscriptionLabel(s))),
                ],
                onChanged: (v) => setState(() => _status = v!),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _cycle,
                decoration: const InputDecoration(labelText: 'Ciclo'),
                items: const [
                  DropdownMenuItem(value: 'monthly', child: Text('Mensal')),
                  DropdownMenuItem(value: 'yearly', child: Text('Anual')),
                ],
                onChanged: (v) => _cycle = v!,
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                icon: const Icon(Icons.event_outlined),
                label: Text(
                  '${_status == 'trialing' ? 'Fim do teste' : 'Fim do período'}: '
                  '${_end == null ? 'não definido' : formatDate(_end!)}',
                ),
                onPressed: () async {
                  final now = DateTime.now();
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _end ?? now,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(now.year + 5),
                  );
                  // Vale até o fim do dia escolhido.
                  if (d != null) setState(() => _end = DateTime(d.year, d.month, d.day, 23, 59, 59));
                },
              ),
              const SizedBox(height: 12),
              const Text(
                'Isto controla o acesso. Nenhuma cobrança é feita.',
                style: TextStyle(color: AppColors.muted, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            if (!suspended) {
              final yes = await confirm(
                context,
                'Suspender oficina?',
                'Todos os usuários de ${widget.row['trade_name']} perdem o acesso na hora. Os dados são mantidos.',
                'Suspender',
              );
              if (!yes || !context.mounted) return;
            }
            final ok = await runAction(
              context,
              () => api.setCompanyStatus(_id, suspended ? 'active' : 'suspended'),
              success: suspended ? 'Oficina reativada.' : 'Oficina suspensa.',
            );
            if (ok && context.mounted) Navigator.pop(context);
          },
          child: Text(suspended ? 'Reativar oficina' : 'Suspender oficina'),
        ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
        BusyButton(
          label: 'Salvar',
          onPressed: () async {
            final ok = await runAction(
              context,
              () => api.setSubscription(_id, _plan, _status, _cycle, _end),
              success: 'Assinatura atualizada.',
            );
            if (ok && context.mounted) Navigator.pop(context);
          },
        ),
      ],
    );
  }
}
