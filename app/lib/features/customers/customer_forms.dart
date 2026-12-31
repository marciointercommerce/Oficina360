import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/lists.dart';
import '../../core/validators.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/operation_api.dart';

String? _null(String s) => s.trim().isEmpty ? null : s.trim();

/// Devolve o cliente gravado, ou nulo se a pessoa desistiu.
Future<Json?> editCustomer(BuildContext context, String company, [Json? row]) =>
    showDialog<Json>(context: context, barrierDismissible: false, builder: (_) => _CustomerForm(company, row));

Future<Json?> editVehicle(BuildContext context, String company, String customer, [Json? row]) =>
    showDialog<Json>(context: context, barrierDismissible: false, builder: (_) => _VehicleForm(company, customer, row));

class _CustomerForm extends StatefulWidget {
  const _CustomerForm(this.company, this.row);
  final String company;
  final Json? row;
  @override
  State<_CustomerForm> createState() => _CustomerFormState();
}

class _CustomerFormState extends State<_CustomerForm> {
  final _form = GlobalKey<FormState>();
  late final _c = {
    for (final k in [
      'name', 'document', 'phone', 'whatsapp', 'email', 'postal_code', 'street', 'street_number', //
      'complement', 'district', 'city', 'state', 'notes',
    ])
      k: TextEditingController(text: widget.row?[k] as String? ?? ''),
  };

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final f = <String, dynamic>{for (final e in _c.entries) e.key: _null(e.value.text)};
    f['document'] = _null(Validators.normalizeCnpj(_c['document']!.text));
    f['postal_code'] = _null(digits(_c['postal_code']!.text));
    f['state'] = _null(_c['state']!.text.toUpperCase());
    late Json saved;
    final ok = await runAction(context, () async {
      saved = await context.read<OperationApi>().save('customers', widget.company, widget.row, f);
    }, success: 'Cliente salvo.');
    if (ok && mounted) Navigator.pop(context, saved);
  }

  Widget _f(String k, String label, int max, {String? Function(String?)? check, TextInputType? type, int lines = 1}) =>
      TextFormField(
        controller: _c[k],
        maxLength: max,
        maxLines: lines,
        keyboardType: type,
        decoration: InputDecoration(labelText: label, counterText: ''),
        validator: check,
      );

  @override
  Widget build(BuildContext context) => FormDialog(
    title: widget.row == null ? 'Novo cliente' : 'Editar cliente',
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
      BusyButton(label: 'Salvar cliente', onPressed: _save),
    ],
    child: Form(
      key: _form,
      child: FieldGrid([
        (2, _f('name', 'Nome ou razão social', 200, check: Validators.required)),
        (1, _f('document', 'CPF ou CNPJ', 18, check: Validators.document)),
        (1, _f('phone', 'Telefone', 20, type: TextInputType.phone)),
        (1, _f('whatsapp', 'WhatsApp', 20, type: TextInputType.phone)),
        (1, _f('email', 'E-mail', 254, check: (v) => (v ?? '').trim().isEmpty ? null : Validators.email(v))),
        (
          1,
          _f(
            'postal_code',
            'CEP',
            9,
            check: (v) => {0, 8}.contains(digits(v ?? '').length) ? null : 'CEP com 8 números.',
          ),
        ),
        (2, _f('street', 'Endereço', 200)),
        (1, _f('street_number', 'Número', 20)),
        (1, _f('complement', 'Complemento', 100)),
        (1, _f('district', 'Bairro', 100)),
        (2, _f('city', 'Cidade', 100)),
        (
          1,
          _f(
            'state',
            'UF',
            2,
            check: (v) => RegExp(r'^([A-Za-z]{2})?$').hasMatch((v ?? '').trim()) ? null : 'Use a sigla, como SP.',
          ),
        ),
        (3, _f('notes', 'Observações', 4000, lines: 3)),
      ]),
    ),
  );
}

class _VehicleForm extends StatefulWidget {
  const _VehicleForm(this.company, this.customer, this.row);
  final String company, customer;
  final Json? row;
  @override
  State<_VehicleForm> createState() => _VehicleFormState();
}

class _VehicleFormState extends State<_VehicleForm> {
  final _form = GlobalKey<FormState>();
  late final _c = {
    for (final k in ['plate', 'brand', 'model', 'trim_level', 'model_year', 'vin', 'engine', 'odometer_km', 'notes'])
      k: TextEditingController(text: '${widget.row?[k] ?? ''}'),
  };
  late String? _fuel = widget.row?['fuel'] as String?;

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final f = <String, dynamic>{
      for (final e in _c.entries) e.key: _null(e.value.text),
      'customer_id': widget.customer,
      'fuel': _fuel,
      'plate': _null(Validators.normalizePlate(_c['plate']!.text)),
      'vin': _null(_c['vin']!.text.toUpperCase()),
      'model_year': int.tryParse(_c['model_year']!.text),
      'odometer_km': int.tryParse(digits(_c['odometer_km']!.text)),
    };
    late Json saved;
    final ok = await runAction(context, () async {
      saved = await context.read<OperationApi>().save('vehicles', widget.company, widget.row, f);
    }, success: 'Veículo salvo.');
    if (ok && mounted) Navigator.pop(context, saved);
  }

  Widget _f(String k, String label, int max, {String? Function(String?)? check, TextInputType? type, int lines = 1}) =>
      TextFormField(
        controller: _c[k],
        maxLength: max,
        maxLines: lines,
        keyboardType: type,
        decoration: InputDecoration(labelText: label, counterText: ''),
        validator: check,
      );

  @override
  Widget build(BuildContext context) => FormDialog(
    title: widget.row == null ? 'Novo veículo' : 'Editar veículo',
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
      BusyButton(label: 'Salvar veículo', onPressed: _save),
    ],
    child: Form(
      key: _form,
      child: FieldGrid([
        (1, _f('plate', 'Placa', 8, check: Validators.plate)),
        (1, _f('brand', 'Marca', 60, check: Validators.required)),
        (1, _f('model', 'Modelo', 80, check: (v) => (v ?? '').trim().isEmpty ? 'Preencha este campo.' : null)),
        (1, _f('trim_level', 'Versão', 80)),
        (
          1,
          _f(
            'model_year',
            'Ano',
            4,
            type: TextInputType.number,
            check: (v) {
              final s = (v ?? '').trim(), y = int.tryParse(s);
              return s.isEmpty || (y != null && y >= 1900 && y <= DateTime.now().year + 2) ? null : 'Ano inválido.';
            },
          ),
        ),
        (
          1,
          DropdownButtonFormField<String>(
            initialValue: _fuel,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Combustível'),
            items: [for (final e in fuels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => _fuel = v,
          ),
        ),
        (1, _f('engine', 'Motorização', 80)),
        (1, _f('odometer_km', 'Quilometragem', 9, type: TextInputType.number)),
        (
          1,
          _f(
            'vin',
            'Chassi',
            17,
            check: (v) => RegExp(r'^([A-HJ-NPR-Z0-9]{17})?$').hasMatch((v ?? '').trim().toUpperCase())
                ? null
                : 'O chassi tem 17 caracteres.',
          ),
        ),
        (3, _f('notes', 'Observações técnicas', 4000, lines: 3)),
      ]),
    ),
  );
}
