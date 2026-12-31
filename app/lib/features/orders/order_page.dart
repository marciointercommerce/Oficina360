import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../core/format.dart';
import '../../core/lists.dart';
import '../../core/session.dart';
import '../../core/validators.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/operation_api.dart';
import 'order_item_dialog.dart';
import 'order_list.dart';
import 'order_pdf.dart';

class OrderPage extends StatelessWidget {
  const OrderPage({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    final c = context.watch<SessionController>().company!;
    return AsyncView<OrderDetail>(
      load: () => context.read<OperationApi>().order(id),
      builder: (context, d, reload) => _OrderView(company: c, d: d, reload: reload),
    );
  }
}

class _OrderView extends StatelessWidget {
  const _OrderView({required this.company, required this.d, required this.reload});
  final CompanyAccess company;
  final OrderDetail d;
  final Future<void> Function() reload;

  bool can(String action) => company.can('service_orders.$action');

  Future<void> _do(BuildContext context, Future<void> Function() action, String success) async {
    await runAction(context, action, success: success);
    await reload();
  }

  @override
  Widget build(BuildContext context) {
    final o = d.order, customer = o['customers'] as Json?, v = o['vehicles'] as Json?;
    final promised = DateTime.tryParse(o['promised_at'] as String? ?? '');
    return PageFrame(
      title: 'OS ${o['number']}',
      subtitle: [
        customer?['name'],
        if (v != null) '${v['brand']} ${v['model']} ${v['plate'] ?? ''}'.trim(),
        if (promised != null) 'entrega ${formatDateTime(promised)}',
      ].nonNulls.join(' · '),
      action: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          StatusTag(orderStatus[d.status]!, color: statusColor(d.status)),
          ..._actions(context),
        ],
      ),
      children: [
        if (!d.closed && o['approved_total_cents'] != null && d.needsApproval)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Notice(
              'O cliente aprovou ${money(o['approved_total_cents'] as int)}, mas o valor agora é ${money(d.total)}. '
              'Registre a nova aprovação antes de finalizar.',
            ),
          ),
        _items(context),
        _DataSection(key: ValueKey(o['version']), d: d, editable: can('edit') && !d.closed, reload: reload),
        _PhotosSection(
          d: d,
          canAdd: !d.closed && (can('edit') || can('execute')),
          canDelete: !d.closed && can('edit'),
          reload: reload,
        ),
        Section(
          title: 'Histórico',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final h in d.history)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '${formatDateTime(DateTime.parse(h['created_at'] as String))}  ',
                          style: const TextStyle(color: AppColors.muted),
                        ),
                        TextSpan(
                          text: orderStatus[h['to_status']],
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        TextSpan(
                          text: [
                            if ((h['actor_name'] as String).isNotEmpty) ' por ${h['actor_name']}',
                            if ((h['note'] as String).isNotEmpty) ': ${h['note']}',
                          ].join(),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _actions(BuildContext context) {
    final api = context.read<OperationApi>(), o = d.order, s = d.status;
    Future<void> to(String status, String done, {String? ask, String? title}) async {
      String? note;
      if (ask != null) {
        note = await askText(context, title!, ask);
        if (note == null || !context.mounted) return;
      }
      await _do(context, () => api.setStatus(o, status, note), done);
    }

    final hasItems = d.items.isNotEmpty, working = {'approved', 'in_progress', 'awaiting_check'}.contains(s);
    return [
      OutlinedButton.icon(
        icon: const Icon(Icons.picture_as_pdf_outlined),
        label: const Text('Gerar PDF'),
        onPressed: () => runAction(context, () async {
          final row = await context.read<Api>().company(company.id);
          await Printing.sharePdf(bytes: await buildOrderPdf(d, row), filename: 'os-${o['number']}.pdf');
        }),
      ),
      if (can('edit')) ...[
        if (s == 'quote' && hasItems)
          OutlinedButton(
            onPressed: () => to('awaiting_approval', 'Aguardando a aprovação do cliente.'),
            child: const Text('Aguardar aprovação'),
          ),
        if (!d.closed && hasItems && d.needsApproval)
          FilledButton(
            onPressed: () async {
              final r = await showDialog<(String, String)>(context: context, builder: (_) => _ApprovalDialog(d));
              if (r == null || !context.mounted) return;
              await _do(context, () => api.approveOrder(o, r.$1, r.$2), 'Aprovação registrada.');
            },
            child: const Text('Registrar aprovação'),
          ),
        if ({'approved', 'in_progress'}.contains(s))
          OutlinedButton(
            onPressed: () => to('waiting_parts', 'Aguardando peças.'),
            child: const Text('Aguardar peças'),
          ),
        if (s == 'waiting_parts')
          FilledButton(onPressed: () => to('in_progress', 'Execução retomada.'), child: const Text('Peças chegaram')),
        if (working && hasItems && d.allChecked && !d.needsApproval)
          FilledButton(onPressed: () => to('finished', 'OS finalizada.'), child: const Text('Finalizar')),
        if (s == 'finished')
          FilledButton(onPressed: () => to('delivered', 'Entrega registrada.'), child: const Text('Entregar veículo')),
      ],
      if (s == 'finished' && can('approve') && can('edit'))
        TextButton(
          onPressed: () => to('in_progress', 'OS reaberta.', title: 'Reabrir OS', ask: 'Motivo da reabertura'),
          child: const Text('Reabrir'),
        ),
      if (!d.closed && can('delete'))
        TextButton(
          onPressed: () => to('canceled', 'OS cancelada.', title: 'Cancelar OS', ask: 'Motivo do cancelamento'),
          child: const Text('Cancelar OS'),
        ),
    ];
  }

  Widget _items(BuildContext context) {
    final o = d.order, api = context.read<OperationApi>(), edit = can('edit') && !d.closed;
    Future<void> open([Json? item]) async {
      final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => OrderItemDialog(order: o['id'] as String, item: item),
      );
      if (saved ?? false) await reload();
    }

    return Section(
      title: 'Serviços e peças',
      action: edit
          ? TextButton.icon(icon: const Icon(Icons.add), label: const Text('Adicionar item'), onPressed: open)
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (d.items.isEmpty) const Text('Nenhum item ainda.', style: TextStyle(color: AppColors.muted)),
          for (final i in d.items) ...[
            _ItemRow(
              item: i,
              checks: [
                for (final k in d.checks)
                  if (k['item_id'] == i['id']) k,
              ],
              trailing: edit
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Editar item',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => open(i),
                        ),
                        if ({null, 'pending'}.contains(i['exec_status']))
                          IconButton(
                            tooltip: 'Remover item',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => _do(context, () => api.deleteItem(i['id'] as String), 'Item removido.'),
                          ),
                      ],
                    )
                  : null,
              actions: _itemActions(context, i),
            ),
            const Divider(height: 1),
          ],
          const SizedBox(height: 12),
          if (o['discount_cents'] as int > 0)
            Text(
              'Subtotal ${money(o['subtotal_cents'] as int)}, desconto ${money(o['discount_cents'] as int)}',
              textAlign: TextAlign.end,
              style: const TextStyle(color: AppColors.muted),
            ),
          Text(
            'Total ${money(d.total)}',
            textAlign: TextAlign.end,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          if (can('approve') && !d.closed && d.items.isNotEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () async {
                  final t = await askText(
                    context,
                    'Desconto da OS',
                    'Valor do desconto (R\$)',
                    initial: moneyInput(o['discount_cents'] as int),
                    check: (v) => parseMoney(v) == null ? 'Ex.: 50,00' : null,
                  );
                  if (t == null || !context.mounted) return;
                  await _do(context, () => api.setDiscount(o, parseMoney(t)!), 'Desconto atualizado.');
                },
                child: const Text('Alterar desconto'),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _itemActions(BuildContext context, Json i) {
    if (i['kind'] != 'service') return const [];
    final api = context.read<OperationApi>(), id = i['id'] as String, s = i['exec_status'];
    final running = {'approved', 'waiting_parts', 'in_progress'}.contains(d.status);
    return [
      if (running && can('execute') && {'pending', 'rework'}.contains(s))
        OutlinedButton(
          onPressed: () => _do(context, () => api.execute(id, done: false), 'Serviço iniciado.'),
          child: const Text('Iniciar'),
        ),
      if (running && can('execute') && s == 'in_progress')
        FilledButton(
          onPressed: () async {
            final notes = await askText(
              context,
              'Concluir serviço',
              'Observações da execução (opcional)',
              initial: i['exec_notes'] as String,
              required: false,
            );
            if (notes == null || !context.mounted) return;
            await _do(context, () => api.execute(id, done: true, notes: notes), 'Enviado para conferência.');
          },
          child: const Text('Concluir'),
        ),
      if (!d.closed && can('check') && s == 'done')
        FilledButton(
          onPressed: () async {
            final done = await showDialog<bool>(context: context, builder: (_) => _CheckDialog(i));
            if (done ?? false) await reload();
          },
          child: const Text('Conferir'),
        ),
    ];
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item, required this.checks, required this.actions, this.trailing});
  final Json item;
  final List<Json> checks;
  final List<Widget> actions;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final s = item['exec_status'] as String?;
    final executor = (item['employees'] as Json?)?['name'];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item['description'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                      '${quantity(item['quantity'] as num)} ${item['unit']} × ${money(item['unit_price_cents'] as int)}',
                      style: const TextStyle(color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              Text(money(item['total_cents'] as int), style: const TextStyle(fontWeight: FontWeight.w700)),
              ?trailing,
            ],
          ),
          if (s != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  StatusTag(
                    execStatus[s]!,
                    color: switch (s) {
                      'approved' => AppColors.ok,
                      'rework' => AppColors.danger,
                      'done' => AppColors.warn,
                      'in_progress' => AppColors.accent,
                      _ => AppColors.muted,
                    },
                  ),
                  Text(executor == null ? 'Sem executor' : 'Executor: $executor'),
                  ...actions,
                ],
              ),
            ),
          if ((item['exec_notes'] as String).isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text('Execução: ${item['exec_notes']}')),
          for (final k in checks)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                [
                  '${k['result'] == 'approved' ? 'Aprovado' : 'Devolvido'} na conferência em '
                      '${formatDateTime(DateTime.parse(k['created_at'] as String))}',
                  if ((k['notes'] as String).isNotEmpty) k['notes'],
                  if (k['self_check_reason'] != null) 'Exceção, executor conferiu: ${k['self_check_reason']}',
                ].join('. '),
                style: const TextStyle(color: AppColors.muted, fontSize: 13),
              ),
            ),
        ],
      ),
    );
  }
}

class _DataSection extends StatefulWidget {
  const _DataSection({super.key, required this.d, required this.editable, required this.reload});
  final OrderDetail d;
  final bool editable;
  final Future<void> Function() reload;
  @override
  State<_DataSection> createState() => _DataSectionState();
}

class _DataSectionState extends State<_DataSection> {
  late final _o = widget.d.order;
  late final _km = TextEditingController(text: '${_o['odometer_km'] ?? ''}');
  late final _complaint = TextEditingController(text: _o['complaint'] as String);
  late final _diagnosis = TextEditingController(text: _o['diagnosis'] as String);
  late final _notes = TextEditingController(text: _o['notes'] as String);
  late DateTime? _promised = DateTime.tryParse(_o['promised_at'] as String? ?? '');

  @override
  void dispose() {
    for (final c in [_km, _complaint, _diagnosis, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _f(TextEditingController c, String label, {int lines = 3, int max = 4000}) => TextField(
    controller: c,
    readOnly: !widget.editable,
    maxLines: lines,
    maxLength: max,
    decoration: InputDecoration(labelText: label, counterText: ''),
  );

  @override
  Widget build(BuildContext context) => Section(
    title: 'Dados da OS',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FieldGrid(columns: 2, [
          (1, _f(_km, 'Quilometragem na entrada', lines: 1, max: 9)),
          (
            1,
            PromisedButton(value: _promised, onChanged: widget.editable ? (d) => setState(() => _promised = d) : null),
          ),
          (1, _f(_complaint, 'O que o cliente pediu')),
          (1, _f(_diagnosis, 'Diagnóstico', max: 8000)),
          (2, _f(_notes, 'Observações internas (não saem no PDF)', lines: 2)),
        ]),
        if (widget.editable) ...[
          const SizedBox(height: 16),
          BusyButton(
            label: 'Salvar dados',
            onPressed: () async {
              final ok = await runAction(
                context,
                () => context.read<OperationApi>().updateOrder(
                  _o,
                  int.tryParse(digits(_km.text)),
                  _promised,
                  _complaint.text,
                  _diagnosis.text,
                  _notes.text,
                ),
                success: 'Dados salvos.',
              );
              if (ok) await widget.reload();
            },
          ),
        ],
      ],
    ),
  );
}

class _PhotosSection extends StatelessWidget {
  const _PhotosSection({required this.d, required this.canAdd, required this.canDelete, required this.reload});
  final OrderDetail d;
  final bool canAdd, canDelete;
  final Future<void> Function() reload;

  Future<void> _add(BuildContext context) async {
    final api = context.read<OperationApi>();
    // Reduzida no aparelho antes de enviar: economiza dados e armazenamento.
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 80,
    );
    if (file == null || !context.mounted) return;
    final caption = await askText(context, 'Adicionar foto', 'Legenda (opcional)', required: false);
    if (caption == null || !context.mounted) return;
    await runAction(
      context,
      () async => api.addPhoto(d.order, await file.readAsBytes(), file.mimeType ?? 'image/jpeg', caption),
      success: 'Foto adicionada.',
    );
    await reload();
  }

  @override
  Widget build(BuildContext context) {
    final api = context.read<OperationApi>();
    return Section(
      title: 'Fotos',
      action: canAdd
          ? TextButton.icon(
              icon: const Icon(Icons.add_a_photo_outlined),
              label: const Text('Adicionar foto'),
              onPressed: () => _add(context),
            )
          : null,
      child: d.photos.isEmpty
          ? const Text('Nenhuma foto.', style: TextStyle(color: AppColors.muted))
          : Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final p in d.photos)
                  SizedBox(
                    key: ValueKey(p['id']),
                    width: 180,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AsyncView<Uint8List>(
                          load: () => api.photo(p['path'] as String),
                          builder: (context, bytes, _) => InkWell(
                            onTap: () => showDialog<void>(
                              context: context,
                              builder: (c) => Dialog(child: InteractiveViewer(child: Image.memory(bytes))),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.memory(
                                bytes,
                                width: 180,
                                height: 135,
                                fit: BoxFit.cover,
                                semanticLabel: (p['caption'] as String).isEmpty ? 'Foto da OS' : p['caption'] as String,
                              ),
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(child: Text(p['caption'] as String, style: const TextStyle(fontSize: 13))),
                            if (canDelete)
                              IconButton(
                                tooltip: 'Excluir foto',
                                icon: const Icon(Icons.delete_outline, size: 20),
                                onPressed: () async {
                                  final yes = await confirm(
                                    context,
                                    'Excluir foto?',
                                    'A foto será apagada definitivamente.',
                                    'Excluir',
                                  );
                                  if (!yes || !context.mounted) return;
                                  await runAction(context, () => api.deletePhoto(p), success: 'Foto excluída.');
                                  await reload();
                                },
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

class _ApprovalDialog extends StatefulWidget {
  const _ApprovalDialog(this.d);
  final OrderDetail d;
  @override
  State<_ApprovalDialog> createState() => _ApprovalDialogState();
}

class _ApprovalDialogState extends State<_ApprovalDialog> {
  final _form = GlobalKey<FormState>();
  late final _who = TextEditingController(text: (widget.d.order['customers'] as Json?)?['name'] as String?);
  String? _method;

  @override
  void dispose() {
    _who.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormDialog(
    title: 'Aprovação do cliente',
    width: 440,
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
      FilledButton(
        onPressed: () {
          if (_form.currentState!.validate()) Navigator.pop(context, (_who.text, _method!));
        },
        child: Text('Aprovar ${money(widget.d.total)}'),
      ),
    ],
    child: Form(
      key: _form,
      child: FieldGrid(columns: 1, [
        (
          1,
          TextFormField(
            controller: _who,
            maxLength: 120,
            decoration: const InputDecoration(labelText: 'Quem aprovou', counterText: ''),
            validator: Validators.required,
          ),
        ),
        (
          1,
          DropdownButtonFormField<String>(
            decoration: const InputDecoration(labelText: 'Como aprovou'),
            items: [for (final e in approvalMethods.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => _method = v,
            validator: (v) => v == null ? 'Escolha o meio.' : null,
          ),
        ),
      ]),
    ),
  );
}

class _CheckDialog extends StatefulWidget {
  const _CheckDialog(this.item);
  final Json item;
  @override
  State<_CheckDialog> createState() => _CheckDialogState();
}

class _CheckDialogState extends State<_CheckDialog> {
  final _notes = TextEditingController(), _reason = TextEditingController();

  @override
  void dispose() {
    _notes.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _send(bool approved) async {
    final ok = await runAction(
      context,
      () => context.read<OperationApi>().check(
        widget.item['id'] as String,
        approved: approved,
        notes: _notes.text,
        selfReason: _reason.text.trim().isEmpty ? null : _reason.text,
      ),
      success: approved ? 'Serviço conferido.' : 'Devolvido para correção.',
    );
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final self = widget.item['executor_member_id'] == context.read<SessionController>().company!.memberId;
    return FormDialog(
      title: 'Conferir: ${widget.item['description']}',
      width: 480,
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
        OutlinedButton(onPressed: () => _send(false), child: const Text('Devolver')),
        BusyButton(label: 'Aprovar', onPressed: () => _send(true)),
      ],
      child: Column(
        children: [
          TextField(
            controller: _notes,
            maxLines: 3,
            maxLength: 2000,
            decoration: const InputDecoration(
              labelText: 'Observações da conferência',
              helperText: 'Obrigatórias ao devolver.',
              counterText: '',
            ),
          ),
          if (self) ...[
            const SizedBox(height: 16),
            const Notice('Você executou este serviço. A aprovação é uma exceção e ficará registrada.'),
            const SizedBox(height: 16),
            TextField(
              controller: _reason,
              maxLength: 500,
              decoration: const InputDecoration(labelText: 'Justificativa da exceção', counterText: ''),
            ),
          ],
        ],
      ),
    );
  }
}

/// Pede um texto. Nulo se a pessoa desistiu.
Future<String?> askText(
  BuildContext context,
  String title,
  String label, {
  String initial = '',
  bool required = true,
  String? Function(String)? check,
}) => showDialog<String>(
  context: context,
  builder: (_) =>
      _AskText(title, label, initial, check ?? (v) => required && v.trim().length < 3 ? 'Preencha este campo.' : null),
);

class _AskText extends StatefulWidget {
  const _AskText(this.title, this.label, this.initial, this.check);
  final String title, label, initial;
  final String? Function(String) check;
  @override
  State<_AskText> createState() => _AskTextState();
}

class _AskTextState extends State<_AskText> {
  final _form = GlobalKey<FormState>();
  late final _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormDialog(
    title: widget.title,
    width: 420,
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
      FilledButton(
        onPressed: () {
          if (_form.currentState!.validate()) Navigator.pop(context, _c.text.trim());
        },
        child: const Text('Confirmar'),
      ),
    ],
    child: Form(
      key: _form,
      child: TextFormField(
        controller: _c,
        autofocus: true,
        maxLength: 1000,
        decoration: InputDecoration(labelText: widget.label, counterText: ''),
        validator: (v) => widget.check(v ?? ''),
      ),
    ),
  );
}
