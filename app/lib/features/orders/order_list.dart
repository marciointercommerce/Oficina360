import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../core/format.dart';
import '../../core/lists.dart';
import '../../core/session.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/operation_api.dart';
import '../customers/customer_forms.dart';

Color statusColor(String s) => switch (s) {
  'approved' || 'finished' || 'delivered' => AppColors.ok,
  'awaiting_approval' || 'waiting_parts' || 'awaiting_check' => AppColors.warn,
  'in_progress' => AppColors.accent,
  _ => AppColors.muted,
};

class OrderTile extends StatelessWidget {
  const OrderTile(this.row, {super.key});
  final Json row;

  @override
  Widget build(BuildContext context) {
    final promised = DateTime.tryParse(row['promised_at'] as String? ?? '');
    final late = promised != null && promised.isBefore(DateTime.now()) && !closedStatuses.contains(row['status']);
    return ListTile(
      title: Text(
        'OS ${row['number']} · ${row['customer_name'] ?? 'Cliente'}',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text.rich(
        TextSpan(
          text: [row['vehicle'], row['plate'], money(row['total_cents'] as int)].nonNulls.join(' · '),
          children: [
            if (promised != null)
              TextSpan(
                text: ' · ${late ? 'Atrasada, era para' : 'Entrega'} ${formatDate(promised)}',
                style: late ? const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w700) : null,
              ),
          ],
        ),
      ),
      trailing: StatusTag(orderStatus[row['status']]!, color: statusColor(row['status'] as String)),
      onTap: () => context.go('/os/${row['id']}'),
    );
  }
}

class OrdersPage extends StatefulWidget {
  const OrdersPage({super.key, this.status});
  final String? status;
  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> {
  static final _open = [
    for (final s in orderStatus.keys)
      if (!closedStatuses.contains(s)) s,
  ];
  late String _filter = orderStatus.containsKey(widget.status) ? widget.status! : 'open';

  @override
  Widget build(BuildContext context) {
    final c = context.watch<SessionController>().company!;
    return PageFrame(
      title: 'Ordens de serviço',
      action: c.can('service_orders.create')
          ? FilledButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Nova OS'),
              onPressed: () => newOrder(context, c.id),
            )
          : null,
      children: [
        SearchList(
          key: ValueKey(_filter),
          label: 'Buscar por número, cliente ou placa',
          empty: 'Nenhuma ordem de serviço aqui.',
          filters: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (k, label) in [
                ('open', 'Em aberto'),
                ...orderStatus.entries.map((e) => (e.key, e.value)),
                ('all', 'Todas'),
              ])
                ChoiceChip(label: Text(label), selected: _filter == k, onSelected: (_) => setState(() => _filter = k)),
            ],
          ),
          load: (s, o) => context.read<OperationApi>().orders(
            c.id,
            search: s,
            offset: o,
            statuses: switch (_filter) {
              'open' => _open,
              'all' => null,
              final f => [f],
            },
          ),
          itemBuilder: (_, r, _) => OrderTile(r),
        ),
      ],
    );
  }
}

Future<void> newOrder(BuildContext context, String company, {Json? customer}) async {
  final router = GoRouter.of(context);
  final id = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _NewOrderDialog(company, customer),
  );
  if (id != null) router.go('/os/$id');
}

class _NewOrderDialog extends StatefulWidget {
  const _NewOrderDialog(this.company, this.customer);
  final String company;
  final Json? customer;
  @override
  State<_NewOrderDialog> createState() => _NewOrderDialogState();
}

class _NewOrderDialogState extends State<_NewOrderDialog> {
  // Fixo durante o diálogo: tentar de novo após queda de rede não cria duas OS.
  final _id = OperationApi.newId();
  final _odometer = TextEditingController(), _complaint = TextEditingController();
  late Json? _customer = widget.customer;
  String? _vehicle;
  List<Json> _vehicles = [];
  DateTime? _promised;

  @override
  void initState() {
    super.initState();
    if (_customer != null) _loadVehicles();
  }

  @override
  void dispose() {
    _odometer.dispose();
    _complaint.dispose();
    super.dispose();
  }

  Future<void> _loadVehicles([String? select]) => runAction(context, () async {
    final all = await context.read<OperationApi>().vehiclesOf(_customer!['id'] as String);
    if (!mounted) return;
    setState(() {
      _vehicles = [
        for (final v in all)
          if (v['archived_at'] == null) v,
      ];
      _vehicle = select ?? (_vehicles.length == 1 ? _vehicles.first['id'] as String : null);
    });
  });

  void _pick(Json row) {
    setState(() {
      _customer = row;
      _vehicle = null;
      _vehicles = [];
    });
    _loadVehicles();
  }

  Future<void> _create() async {
    final ok = await runAction(
      context,
      () => context.read<OperationApi>().createOrder(
        widget.company,
        _id,
        _customer!['id'] as String,
        _vehicle,
        int.tryParse(digits(_odometer.text)),
        _promised,
        _complaint.text,
      ),
      success: 'OS aberta.',
    );
    if (ok && mounted) Navigator.pop(context, _id);
  }

  @override
  Widget build(BuildContext context) {
    final can = context.read<SessionController>().company!.can('customers.create');
    return FormDialog(
      title: 'Nova ordem de serviço',
      width: 560,
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
        BusyButton(label: 'Abrir OS', onPressed: _customer == null ? null : _create),
      ],
      child: _customer == null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SearchList(
                  label: 'Buscar cliente',
                  empty: 'Nenhum cliente cadastrado ainda.',
                  load: (s, o) => context.read<OperationApi>().customers(widget.company, s, offset: o),
                  itemBuilder: (_, r, _) => ListTile(
                    title: Text(r['name'] as String),
                    subtitle: Text('${r['whatsapp'] ?? r['phone'] ?? ''}'),
                    onTap: () => _pick(r),
                  ),
                ),
                if (can)
                  TextButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('Cadastrar novo cliente'),
                    onPressed: () async {
                      final row = await editCustomer(context, widget.company);
                      if (row != null && mounted) _pick(row);
                    },
                  ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(_customer!['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                  trailing: TextButton(
                    onPressed: () => setState(() => _customer = null),
                    child: const Text('Trocar cliente'),
                  ),
                ),
                DropdownButtonFormField<String?>(
                  key: ValueKey('${_customer!['id']}${_vehicles.length}$_vehicle'),
                  initialValue: _vehicle,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Veículo'),
                  items: [
                    const DropdownMenuItem(child: Text('Sem veículo (peça avulsa)')),
                    for (final v in _vehicles)
                      DropdownMenuItem(
                        value: v['id'] as String,
                        child: Text('${v['brand']} ${v['model']} ${v['plate'] ?? ''}'),
                      ),
                  ],
                  onChanged: (v) => _vehicle = v,
                ),
                if (can)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text('Cadastrar veículo'),
                      onPressed: () async {
                        final v = await editVehicle(context, widget.company, _customer!['id'] as String);
                        if (v != null && mounted) await _loadVehicles(v['id'] as String);
                      },
                    ),
                  ),
                const SizedBox(height: 12),
                FieldGrid(columns: 2, [
                  (
                    1,
                    TextField(
                      controller: _odometer,
                      maxLength: 9,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Quilometragem', counterText: ''),
                    ),
                  ),
                  (1, PromisedButton(value: _promised, onChanged: (d) => setState(() => _promised = d))),
                  (
                    2,
                    TextField(
                      controller: _complaint,
                      maxLength: 4000,
                      maxLines: 3,
                      decoration: const InputDecoration(labelText: 'O que o cliente pediu', counterText: ''),
                    ),
                  ),
                ]),
              ],
            ),
    );
  }
}

class PromisedButton extends StatelessWidget {
  const PromisedButton({super.key, required this.value, required this.onChanged});
  final DateTime? value;
  final ValueChanged<DateTime?>? onChanged;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    icon: const Icon(Icons.event_outlined),
    label: Text(value == null ? 'Previsão de entrega' : 'Entrega: ${formatDateTime(value!)}'),
    onPressed: onChanged == null
        ? null
        : () async {
            final now = DateTime.now(), start = value?.toLocal() ?? now;
            final d = await showDatePicker(
              context: context,
              initialDate: start,
              firstDate: DateTime(start.isBefore(now) ? start.year : now.year),
              lastDate: DateTime(now.year + 3),
            );
            if (d == null || !context.mounted) return;
            final t = await showTimePicker(
              context: context,
              initialTime: value == null ? const TimeOfDay(hour: 18, minute: 0) : TimeOfDay.fromDateTime(start),
            );
            if (t != null) onChanged!(DateTime(d.year, d.month, d.day, t.hour, t.minute));
          },
  );
}
