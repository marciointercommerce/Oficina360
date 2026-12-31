import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/lists.dart';
import '../../core/validators.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/operation_api.dart';

/// Formulário comum ao catálogo da oficina, ao mestre e às sugestões.
/// O preço só existe no catálogo da oficina.
class ItemForm extends StatefulWidget {
  const ItemForm({
    super.key,
    required this.title,
    required this.categories,
    required this.onSave,
    this.row,
    this.local = false,
    this.checkSimilar = false,
    this.notice,
    this.saveLabel = 'Salvar item',
  });
  final String title, saveLabel;
  final String? notice;
  final List<Json> categories;
  final Json? row;
  final bool local, checkSimilar;
  final Future<void> Function(Json fields) onSave;

  @override
  State<ItemForm> createState() => _ItemFormState();
}

class _ItemFormState extends State<ItemForm> {
  final _form = GlobalKey<FormState>();
  late final _c = {
    for (final k in ['name', 'code', 'description', 'application', 'procedure', 'unit', 'estimated_minutes'])
      k: TextEditingController(text: '${widget.row?[k] ?? (k == 'unit' ? 'un' : '')}'),
    'price': TextEditingController(text: moneyInput(widget.row?['price_cents'] as int?)),
  };
  late String _kind = widget.row?['kind'] as String? ?? 'service';
  late String? _category = widget.row?['category_code'] as String?;
  List<Json> _similar = [];

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _lookSimilar() async {
    if (!widget.checkSimilar || _c['name']!.text.trim().length < 4) return;
    try {
      final r = await context.read<OperationApi>().similar(_c['name']!.text);
      if (mounted) setState(() => _similar = r);
    } catch (_) {
      // Só um aviso: o servidor confere a duplicidade ao enviar.
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    String t(String k) => _c[k]!.text.trim();
    final ok = await runAction(
      context,
      () => widget.onSave({
        'kind': _kind,
        'name': t('name'),
        'category_code': _category,
        'description': t('description'),
        'application': t('application'),
        'unit': t('unit'),
        'procedure': t('procedure'),
        'estimated_minutes': int.tryParse(t('estimated_minutes')),
        if (widget.local) 'code': t('code').isEmpty ? null : t('code'),
        if (widget.local) 'price_cents': t('price').isEmpty ? null : parseMoney(t('price')),
      }),
      success: 'Salvo.',
    );
    if (ok && mounted) Navigator.pop(context, true);
  }

  Widget _f(String k, String label, int max, {String? Function(String?)? check, int lines = 1, VoidCallback? done}) =>
      Focus(
        onFocusChange: (on) => on ? null : done?.call(),
        child: TextFormField(
          controller: _c[k],
          maxLength: max,
          maxLines: lines,
          decoration: InputDecoration(labelText: label, counterText: ''),
          validator: check,
        ),
      );

  @override
  Widget build(BuildContext context) => FormDialog(
    title: widget.title,
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
      BusyButton(label: widget.saveLabel, onPressed: _save),
    ],
    child: Form(
      key: _form,
      child: Column(
        children: [
          if (widget.notice != null) Padding(padding: const EdgeInsets.only(bottom: 16), child: Notice(widget.notice!)),
          if (_similar.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Notice(
                'Itens parecidos no catálogo mestre: ${_similar.map((s) => s['name']).join(', ')}. '
                'Confira se algum já atende.',
              ),
            ),
          FieldGrid([
            (3, _f('name', 'Nome', 160, check: Validators.required, done: _lookSimilar)),
            (
              1,
              DropdownButtonFormField<String>(
                initialValue: _kind,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Tipo'),
                items: [for (final e in itemKinds.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setState(() => _kind = v!),
              ),
            ),
            (
              1,
              DropdownButtonFormField<String>(
                initialValue: _category,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Categoria'),
                items: [
                  for (final c in widget.categories)
                    DropdownMenuItem(value: c['code'] as String, child: Text(c['name'] as String)),
                ],
                onChanged: (v) => _category = v,
                validator: (v) => v == null ? 'Escolha a categoria.' : null,
              ),
            ),
            (1, _f('unit', 'Unidade', 10, check: (v) => (v ?? '').trim().isEmpty ? 'Ex.: un, L, jg.' : null)),
            if (widget.local) ...[
              (
                1,
                _f(
                  'price',
                  'Preço de venda (R\$)',
                  15,
                  check: (v) => (v ?? '').trim().isEmpty || parseMoney(v!) != null ? null : 'Ex.: 1.250,00',
                ),
              ),
              (1, _f('code', 'Código interno', 40)),
            ],
            (
              1,
              _f(
                'estimated_minutes',
                'Tempo estimado (min)',
                5,
                check: (v) => RegExp(r'^([1-9]\d{0,4})?$').hasMatch((v ?? '').trim()) ? null : 'Só números.',
              ),
            ),
            (3, _f('application', 'Aplicação (veículos, motores)', 500)),
            (3, _f('description', 'Descrição', 2000, lines: 2)),
            (3, _f('procedure', 'Procedimento', 8000, lines: 3)),
          ]),
        ],
      ),
    ),
  );
}

String itemSubtitle(Json r, Map<String, String> categories) => [
  itemKinds[r['kind']],
  categories[r['category_code']],
  if ((r['application'] as String).isNotEmpty) r['application'],
  if (r['estimated_minutes'] != null) '${r['estimated_minutes']} min',
].nonNulls.join(' · ');

class KindFilter extends StatelessWidget {
  const KindFilter({super.key, required this.value, required this.onChanged});
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    children: [
      for (final (k, label) in [(null, 'Todos'), ('service', 'Serviços'), ('part', 'Peças'), ('product', 'Produtos')])
        ChoiceChip(label: Text(label), selected: value == k, onSelected: (_) => onChanged(k)),
    ],
  );
}
