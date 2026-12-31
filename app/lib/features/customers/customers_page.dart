import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../core/format.dart';
import '../../core/lists.dart';
import '../../core/session.dart';
import '../../core/validators.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/operation_api.dart';
import '../orders/order_list.dart';
import 'customer_forms.dart';

class CustomersPage extends StatefulWidget {
  const CustomersPage({super.key});
  @override
  State<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends State<CustomersPage> {
  bool _archived = false;

  @override
  Widget build(BuildContext context) {
    final c = context.watch<SessionController>().company!;
    return PageFrame(
      title: 'Clientes',
      action: c.can('customers.create')
          ? FilledButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Novo cliente'),
              onPressed: () async {
                final router = GoRouter.of(context), row = await editCustomer(context, c.id);
                if (row != null) router.go('/clientes/${row['id']}');
              },
            )
          : null,
      children: [
        SearchList(
          key: ValueKey(_archived),
          label: 'Buscar por nome, CPF, CNPJ, telefone ou e-mail',
          empty: _archived ? 'Nenhum cliente arquivado.' : 'Nenhum cliente cadastrado ainda.',
          filters: Align(
            alignment: Alignment.centerLeft,
            child: FilterChip(
              label: const Text('Arquivados'),
              selected: _archived,
              onSelected: (v) => setState(() => _archived = v),
            ),
          ),
          load: (s, o) => context.read<OperationApi>().customers(c.id, s, offset: o, archived: _archived),
          itemBuilder: (context, r, _) => ListTile(
            title: Text(r['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(
              [
                if (r['document'] != null) Validators.formatDocument(r['document'] as String),
                r['whatsapp'] ?? r['phone'],
              ].nonNulls.join(' · '),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go('/clientes/${r['id']}'),
          ),
        ),
      ],
    );
  }
}

class CustomerPage extends StatelessWidget {
  const CustomerPage({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    final c = context.watch<SessionController>().company!, api = context.read<OperationApi>();
    return AsyncView<(Json, List<Json>)>(
      load: () => (api.byId('customers', id), api.vehiclesOf(id)).wait,
      builder: (context, d, reload) {
        final (row, vehicles) = d;
        final archived = row['archived_at'] != null;
        final address = [
          [row['street'], row['street_number']].nonNulls.join(', '),
          row['complement'],
          row['district'],
          [row['city'], row['state']].nonNulls.join('/'),
        ].nonNulls.where((x) => '$x'.isNotEmpty).join(', ');
        Future<void> archive() async {
          await runAction(
            context,
            () => api.save('customers', c.id, row, {
              'archived_at': archived ? null : DateTime.now().toUtc().toIso8601String(),
            }),
            success: archived ? 'Cliente reativado.' : 'Cliente arquivado.',
          );
          await reload();
        }

        return PageFrame(
          title: row['name'] as String,
          subtitle: [
            if (row['document'] != null) Validators.formatDocument(row['document'] as String),
            if (archived) 'Arquivado',
          ].join(' · '),
          action: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (c.can('customers.edit')) ...[
                OutlinedButton(onPressed: archive, child: Text(archived ? 'Reativar' : 'Arquivar')),
                OutlinedButton(
                  onPressed: () async {
                    if (await editCustomer(context, c.id, row) != null) await reload();
                  },
                  child: const Text('Editar'),
                ),
              ],
              if (c.can('service_orders.create') && !archived)
                FilledButton(
                  onPressed: () => newOrder(context, c.id, customer: row),
                  child: const Text('Abrir OS'),
                ),
            ],
          ),
          children: [
            Section(
              title: 'Contato',
              child: SelectableText(
                [
                  if (row['phone'] != null) 'Telefone: ${row['phone']}',
                  if (row['whatsapp'] != null) 'WhatsApp: ${row['whatsapp']}',
                  if (row['email'] != null) 'E-mail: ${row['email']}',
                  if (address.isNotEmpty) address,
                  if (row['notes'] != null) '\n${row['notes']}',
                ].join('\n').ifEmpty('Nenhum contato informado.'),
              ),
            ),
            Section(
              title: 'Veículos',
              action: c.can('customers.create') && !archived
                  ? TextButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text('Adicionar veículo'),
                      onPressed: () async {
                        if (await editVehicle(context, c.id, id) != null) await reload();
                      },
                    )
                  : null,
              child: vehicles.isEmpty
                  ? const Text('Nenhum veículo cadastrado.', style: TextStyle(color: AppColors.muted))
                  : Column(
                      children: [
                        for (final v in vehicles)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text('${v['brand']} ${v['model']} ${v['trim_level'] ?? ''}'.trim()),
                            subtitle: Text(
                              [
                                v['plate'] ?? 'Sem placa',
                                v['model_year'],
                                fuels[v['fuel']],
                                if (v['odometer_km'] != null) '${v['odometer_km']} km',
                                if (v['archived_at'] != null) 'Arquivado',
                              ].nonNulls.join(' · '),
                            ),
                            trailing: c.can('customers.edit')
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'Editar veículo',
                                        icon: const Icon(Icons.edit_outlined),
                                        onPressed: () async {
                                          if (await editVehicle(context, c.id, id, v) != null) await reload();
                                        },
                                      ),
                                      IconButton(
                                        tooltip: v['archived_at'] == null ? 'Arquivar veículo' : 'Reativar veículo',
                                        icon: Icon(
                                          v['archived_at'] == null ? Icons.archive_outlined : Icons.unarchive_outlined,
                                        ),
                                        onPressed: () async {
                                          await runAction(
                                            context,
                                            () => api.save('vehicles', c.id, v, {
                                              'archived_at': v['archived_at'] == null
                                                  ? DateTime.now().toUtc().toIso8601String()
                                                  : null,
                                            }),
                                            success: 'Veículo atualizado.',
                                          );
                                          await reload();
                                        },
                                      ),
                                    ],
                                  )
                                : null,
                          ),
                      ],
                    ),
            ),
            if (c.can('service_orders.view'))
              Section(
                title: 'Histórico de serviços',
                child: AsyncView<List<Json>>(
                  load: () => api.orders(c.id, customer: id),
                  builder: (context, orders, _) => orders.isEmpty
                      ? const Text('Nenhuma ordem de serviço.', style: TextStyle(color: AppColors.muted))
                      : Column(children: [for (final o in orders) OrderTile(o)]),
                ),
              ),
            if (c.can('customers.delete'))
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () async {
                    final router = GoRouter.of(context);
                    final yes = await confirm(
                      context,
                      'Excluir cliente?',
                      'A exclusão é definitiva e só é possível para quem não tem veículos nem ordens de serviço.',
                      'Excluir',
                    );
                    if (!yes || !context.mounted) return;
                    if (await runAction(context, () => api.remove('customers', id), success: 'Cliente excluído.')) {
                      router.go('/clientes');
                    }
                  },
                  child: const Text('Excluir cliente'),
                ),
              ),
          ],
        );
      },
    );
  }
}

extension on String {
  String ifEmpty(String other) => trim().isEmpty ? other : this;
}
