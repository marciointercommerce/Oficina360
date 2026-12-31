import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/session.dart';
import '../../core/validators.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';

class CompanyPage extends StatelessWidget {
  const CompanyPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.watch<SessionController>().company;
    if (c == null) return const SizedBox.shrink();
    return AsyncView<Json>(
      load: () => context.read<Api>().company(c.id),
      builder: (_, row, _) => _CompanyForm(company: c, row: row),
    );
  }
}

class _CompanyForm extends StatefulWidget {
  const _CompanyForm({required this.company, required this.row});
  final CompanyAccess company;
  final Json row;
  @override
  State<_CompanyForm> createState() => _CompanyFormState();
}

class _CompanyFormState extends State<_CompanyForm> {
  static const _labels = {
    'trade_name': ('Nome fantasia', 200, 2),
    'responsible_name': ('Responsável', 120, 1),
    'phone': ('Telefone', 20, 1),
    'email': ('E-mail', 254, 2),
    'postal_code': ('CEP', 9, 1),
    'street': ('Endereço', 200, 2),
    'street_number': ('Número', 20, 1),
    'complement': ('Complemento', 100, 1),
    'district': ('Bairro', 100, 1),
    'city': ('Cidade', 100, 1),
    'state': ('UF', 2, 1),
  };
  final _form = GlobalKey<FormState>();
  late final _fields = {for (final k in _labels.keys) k: TextEditingController(text: widget.row[k] as String? ?? '')};

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  String? _validate(String key, String? v) {
    final s = (v ?? '').trim();
    if (key == 'trade_name') return Validators.required(v);
    if (s.isEmpty) return null;
    return switch (key) {
      'email' => Validators.email(v),
      'postal_code' => RegExp(r'^\d{5}-?\d{3}$').hasMatch(s) ? null : 'CEP com 8 números.',
      'state' => RegExp(r'^[A-Za-z]{2}$').hasMatch(s) ? null : 'Use a sigla, como SP.',
      _ => null,
    };
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final session = context.read<SessionController>(), api = context.read<Api>();
    await runAction(context, () async {
      await api.saveCompany(widget.company.id, {
        for (final e in _fields.entries)
          e.key: switch (e.key) {
            'postal_code' => e.value.text.replaceAll('-', ''),
            'state' => e.value.text.toUpperCase(),
            _ => e.value.text,
          },
      });
      await session.reload();
    }, success: 'Dados salvos.');
  }

  @override
  Widget build(BuildContext context) {
    final editable = widget.company.can('company.edit');
    return PageFrame(
      title: 'Dados da oficina',
      subtitle: '${widget.row['legal_name']} · CNPJ ${Validators.formatCnpj(widget.row['cnpj'] as String)}',
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Form(
              key: _form,
              child: LayoutBuilder(
                builder: (context, box) {
                  final cols = box.maxWidth >= 640 ? 3 : 1;
                  final unit = (box.maxWidth - 16 * (cols - 1)) / cols;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 16,
                        runSpacing: 16,
                        children: [
                          for (final MapEntry(key: k, value: (label, max, span)) in _labels.entries)
                            SizedBox(
                              width: cols == 1 ? unit : unit * span + 16 * (span - 1),
                              child: TextFormField(
                                controller: _fields[k],
                                readOnly: !editable,
                                maxLength: max,
                                decoration: InputDecoration(labelText: label, counterText: ''),
                                validator: (v) => _validate(k, v),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      if (editable) BusyButton(label: 'Salvar dados', onPressed: _save),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Text('CNPJ e razão social só podem ser alterados pelo suporte do Oficina 360.'),
      ],
    );
  }
}
