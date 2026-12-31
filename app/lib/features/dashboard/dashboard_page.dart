import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../core/format.dart';
import '../../core/session.dart';
import '../../core/validators.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/operation_api.dart';

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SessionController>(), c = s.company;
    if (c == null) return const SizedBox.shrink();
    final first = s.data!.fullName.split(' ').first;
    final trial = c.subscriptionStatus == 'trialing' && c.trialEndsAt != null;
    return PageFrame(
      title: first.isEmpty ? 'Início' : 'Olá, $first',
      subtitle: '${c.name} · CNPJ ${Validators.formatCnpj(c.cnpj)}',
      children: [
        if (c.can('service_orders.view')) ...[
          AsyncView<Map<String, int>>(
            load: () => context.read<OperationApi>().orderCounts(c.id),
            builder: (context, counts, _) => Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                for (final (status, detail) in const [
                  ('awaiting_approval', 'Clientes para contatar'),
                  ('waiting_parts', 'Paradas por falta de peça'),
                  ('in_progress', 'Sendo feitas agora'),
                  ('awaiting_check', 'Prontas para conferir'),
                  ('finished', 'Prontas para entregar'),
                ])
                  _Tile(
                    label: orderStatus[status]!,
                    value: '${counts[status] ?? 0}',
                    detail: detail,
                    onTap: () => context.go('/os?situacao=$status'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 32),
          Text('Conta', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
        ],
        Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            _Tile(
              label: 'Plano',
              value: c.plan ?? '-',
              detail: trial ? 'Teste até ${formatDate(c.trialEndsAt!)}' : subscriptionLabel(c.subscriptionStatus),
            ),
            if (c.can('users.view') && c.can('company.view'))
              AsyncView<(int, int?)>(
                load: () async {
                  final api = context.read<Api>();
                  final (m, l) = await (api.members(c.id), api.userLimit(c.id)).wait;
                  return (m.where((x) => x['status'] == 'active').length, l);
                },
                builder: (context, d, _) => _Tile(
                  label: 'Usuários ativos',
                  value: '${d.$1}',
                  detail: d.$2 == null ? 'Sem limite no plano' : 'de ${d.$2} no plano',
                  onTap: () => context.go('/usuarios'),
                ),
              ),
            _Tile(label: 'Seu perfil', value: c.role, detail: s.email),
          ],
        ),
      ],
    );
  }
}

String subscriptionLabel(String? s) => switch (s) {
  'trialing' => 'Em teste',
  'active' => 'Assinatura ativa',
  'past_due' => 'Pagamento pendente',
  'canceled' => 'Cancelada',
  _ => 'Sem assinatura',
};

class _Tile extends StatelessWidget {
  const _Tile({required this.label, required this.value, required this.detail, this.onTap});
  final String label, value, detail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 280,
    child: Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 8),
              Text(value, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(detail, style: const TextStyle(color: AppColors.muted)),
            ],
          ),
        ),
      ),
    ),
  );
}
