import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/lists.dart';
import '../../core/session.dart';
import '../../core/validators.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/operation_api.dart';

/// Inclui (do catálogo ou avulso) ou altera um item da OS.
class OrderItemDialog extends StatefulWidget {
  const OrderItemDialog({super.key, required this.order, this.item});
  final String order;
  final Json? item;
  @override
  State<OrderItemDialog> createState() => _OrderItemDialogState();
}

class _OrderItemDialogState extends State<OrderItemDialog> {
  final _form = GlobalKey<FormState>();
  late final _id = widget.item?['id'] as String? ?? OperationApi.newId();
  late String _kind = widget.item?['kind'] as String? ?? 'service';
  late String? _catalog = widget.item?['catalog_item_id'] as String?;
  late String? _executor = widget.item?['executor_id'] as String?;
  late final _name = TextEditingController(text: widget.item?['description'] as String?);
  late final _qty = TextEditingController(text: quantity(widget.item?['quantity'] as num? ?? 1));
  late final _price = TextEditingController(text: moneyInput(widget.item?['unit_price_cents'] as int?));
  late final _unit = TextEditingController(text: widget.item?['unit'] as String? ?? 'sv');
  late bool _choosing = widget.item == null && context.read<SessionController>().company!.can('catalog.view');

  bool get _started => widget.item != null && !{null, 'pending'}.contains(widget.item!['exec_status']);

  @override
  void dispose() {
    for (final c in [_name, _qty, _price, _unit]) {
      c.dispose();
    }
    super.dispose();
  }

  void _use(Json r) => setState(() {
    _choosing = false;
    _catalog = r['id'] as String;
    _kind = r['kind'] as String;
    _name.text = r['name'] as String;
    _unit.text = r['unit'] as String;
    _price.text = moneyInput(r['price_cents'] as int?);
  });

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final ok = await runAction(
      context,
      () => context.read<OperationApi>().saveItem(widget.order, _id, {
        'kind': _kind,
        'catalog_item_id': _catalog,
        'description': _name.text,
        'unit': _unit.text,
        'quantity': parseQuantity(_qty.text),
        'unit_price_cents': parseMoney(_price.text),
        'executor_id': _kind == 'service' ? _executor : null,
      }),
      success: 'Item salvo.',
    );
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.read<SessionController>().company!, api = context.read<OperationApi>();
    if (_choosing) {
      return FormDialog(
        title: 'Adicionar item',
        width: 560,
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
          OutlinedButton(onPressed: () => setState(() => _choosing = false), child: const Text('Item avulso')),
        ],
        child: SearchList(
          label: 'Buscar no catálogo da oficina',
          empty: 'O catálogo está vazio. Use "Item avulso" ou importe do catálogo mestre.',
          load: (s, o) => api.catalog(c.id, s, offset: o),
          itemBuilder: (_, r, _) => ListTile(
            title: Text(r['name'] as String),
            subtitle: Text(itemKinds[r['kind']]!),
            trailing: Text(money(r['price_cents'] as int?)),
            onTap: () => _use(r),
          ),
        ),
      );
    }
    return FormDialog(
      title: widget.item == null ? 'Adicionar item' : 'Editar item',
      width: 560,
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
        BusyButton(label: 'Salvar item', onPressed: _save),
      ],
      child: Form(
        key: _form,
        child: FieldGrid([
          (
            3,
            TextFormField(
              controller: _name,
              readOnly: _started,
              maxLength: 300,
              decoration: InputDecoration(
                labelText: 'Descrição',
                counterText: '',
                helperText: _started ? 'O serviço já começou: só quantidade e preço podem mudar.' : null,
              ),
              validator: Validators.required,
            ),
          ),
          if (widget.item == null && _catalog == null)
            (
              3,
              DropdownButtonFormField<String>(
                initialValue: _kind,
                decoration: const InputDecoration(labelText: 'Tipo'),
                items: [for (final e in itemKinds.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setState(() {
                  _kind = v!;
                  _unit.text = v == 'service' ? 'sv' : 'un';
                }),
              ),
            ),
          (
            1,
            TextFormField(
              controller: _qty,
              decoration: const InputDecoration(labelText: 'Quantidade'),
              validator: (v) => parseQuantity(v ?? '') == null ? 'Ex.: 1 ou 2,5' : null,
            ),
          ),
          (
            1,
            TextFormField(
              controller: _unit,
              maxLength: 10,
              decoration: const InputDecoration(labelText: 'Unidade', counterText: ''),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Ex.: un, L.' : null,
            ),
          ),
          (
            1,
            TextFormField(
              controller: _price,
              decoration: const InputDecoration(labelText: 'Preço unitário (R\$)'),
              validator: (v) => parseMoney(v ?? '') == null ? 'Ex.: 120,00' : null,
            ),
          ),
          if (_kind == 'service' && c.can('employees.view') && !_started)
            (
              3,
              AsyncView<List<Json>>(
                load: () => api.employees(c.id),
                builder: (_, rows, _) => DropdownButtonFormField<String?>(
                  initialValue: rows.any((r) => r['id'] == _executor && r['is_active'] == true) ? _executor : null,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Quem vai executar'),
                  items: [
                    const DropdownMenuItem(child: Text('Definir depois')),
                    for (final r in rows)
                      if (r['is_active'] == true)
                        DropdownMenuItem(value: r['id'] as String, child: Text(r['name'] as String)),
                  ],
                  onChanged: (v) => _executor = v,
                ),
              ),
            ),
        ]),
      ),
    );
  }
}
