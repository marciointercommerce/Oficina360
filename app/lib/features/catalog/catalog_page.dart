import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../core/format.dart';
import '../../core/lists.dart';
import '../../core/session.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/operation_api.dart';
import 'item_form.dart';

const _contribution = {
  'pending': ('Em análise', AppColors.warn),
  'changes_requested': ('Pede ajustes', AppColors.danger),
  'approved': ('Aprovada', AppColors.ok),
  'rejected': ('Recusada', AppColors.muted),
};

class CatalogPage extends StatefulWidget {
  const CatalogPage({super.key});
  @override
  State<CatalogPage> createState() => _CatalogPageState();
}

class _CatalogPageState extends State<CatalogPage> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.watch<SessionController>().company!;
    return AsyncView<List<Json>>(
      load: () => context.read<OperationApi>().categories(),
      builder: (context, categories, _) => PageFrame(
        title: 'Catálogo',
        subtitle: 'Seus preços são privados e nunca aparecem para outras oficinas.',
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 0, label: Text('Da oficina')),
                ButtonSegment(value: 1, label: Text('Mestre')),
                ButtonSegment(value: 2, label: Text('Sugestões')),
              ],
              selected: {_tab},
              onSelectionChanged: (s) => setState(() => _tab = s.first),
            ),
          ),
          const SizedBox(height: 20),
          switch (_tab) {
            0 => _LocalTab(company: c, categories: categories),
            1 => _MasterTab(company: c, categories: categories),
            _ => _SuggestionsTab(company: c, categories: categories),
          },
        ],
      ),
    );
  }
}

Map<String, String> _names(List<Json> categories) => {
  for (final c in categories) c['code'] as String: c['name'] as String,
};

class _LocalTab extends StatefulWidget {
  const _LocalTab({required this.company, required this.categories});
  final CompanyAccess company;
  final List<Json> categories;
  @override
  State<_LocalTab> createState() => _LocalTabState();
}

class _LocalTabState extends State<_LocalTab> {
  final _list = GlobalKey<SearchListState>();
  String? _kind;
  bool _archived = false;

  Future<void> _edit([Json? row]) async {
    final api = context.read<OperationApi>();
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ItemForm(
        title: row == null ? 'Novo item' : 'Editar item',
        categories: widget.categories,
        row: row,
        local: true,
        checkSimilar: row == null,
        onSave: (f) => api.save('catalog_items', widget.company.id, row, f),
      ),
    );
    if (saved ?? false) await _list.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.company, api = context.read<OperationApi>(), names = _names(widget.categories);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (c.can('catalog.create'))
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(icon: const Icon(Icons.add), label: const Text('Novo item'), onPressed: _edit),
            ),
          ),
        SearchList(
          key: _list,
          label: 'Buscar por nome, código ou aplicação',
          empty: 'Nenhum item aqui. Cadastre um item ou importe do catálogo mestre.',
          filters: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              KindFilter(
                value: _kind,
                onChanged: (v) {
                  setState(() => _kind = v);
                  _list.currentState?.reload();
                },
              ),
              FilterChip(
                label: const Text('Arquivados'),
                selected: _archived,
                onSelected: (v) {
                  setState(() => _archived = v);
                  _list.currentState?.reload();
                },
              ),
            ],
          ),
          load: (s, o) => api.catalog(c.id, s, offset: o, kind: _kind, archived: _archived),
          itemBuilder: (context, r, reload) => ListTile(
            title: Text(r['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text([?r['code'], itemSubtitle(r, names)].join(' · ')),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  money(r['price_cents'] as int?),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: r['price_cents'] == null ? AppColors.warn : null,
                  ),
                ),
                if (c.can('catalog.edit')) ...[
                  IconButton(tooltip: 'Editar item', icon: const Icon(Icons.edit_outlined), onPressed: () => _edit(r)),
                  IconButton(
                    tooltip: _archived ? 'Reativar item' : 'Arquivar item',
                    icon: Icon(_archived ? Icons.unarchive_outlined : Icons.archive_outlined),
                    onPressed: () async {
                      await runAction(
                        context,
                        () => api.save('catalog_items', c.id, r, {
                          'archived_at': _archived ? null : DateTime.now().toUtc().toIso8601String(),
                        }),
                        success: _archived ? 'Item reativado.' : 'Item arquivado.',
                      );
                      reload();
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MasterTab extends StatefulWidget {
  const _MasterTab({required this.company, required this.categories});
  final CompanyAccess company;
  final List<Json> categories;
  @override
  State<_MasterTab> createState() => _MasterTabState();
}

class _MasterTabState extends State<_MasterTab> {
  final _list = GlobalKey<SearchListState>();
  final _selected = <String>{};
  final _imported = <String>{};
  String? _kind;

  @override
  Widget build(BuildContext context) {
    final c = widget.company, api = context.read<OperationApi>(), names = _names(widget.categories);
    final can = c.can('catalog.create');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (can)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: BusyButton(
                label: _selected.isEmpty ? 'Selecione itens para importar' : 'Importar ${_selected.length}',
                onPressed: _selected.isEmpty
                    ? null
                    : () async {
                        final ok = await runAction(
                          context,
                          () => api.importMaster(c.id, _selected.toList()),
                          success: 'Itens importados sem preço. Defina os valores em "Da oficina".',
                        );
                        if (!ok || !mounted) return;
                        setState(_selected.clear);
                        await _list.currentState?.reload();
                      },
              ),
            ),
          ),
        SearchList(
          key: _list,
          label: 'Buscar no catálogo mestre',
          empty: 'O catálogo mestre está vazio.',
          filters: KindFilter(
            value: _kind,
            onChanged: (v) {
              setState(() => _kind = v);
              _list.currentState?.reload();
            },
          ),
          load: (s, o) async {
            final rows = await api.masterItems(s, offset: o, kind: _kind);
            _imported.addAll(await api.importedMasterIds(c.id, [for (final r in rows) r['id'] as String]));
            return rows;
          },
          itemBuilder: (context, r, _) {
            final id = r['id'] as String, has = _imported.contains(id);
            return CheckboxListTile(
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(r['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(itemSubtitle(r, names)),
              secondary: has ? const StatusTag('Importado', color: AppColors.ok) : null,
              value: has || _selected.contains(id),
              onChanged: has || !can ? null : (v) => setState(() => v! ? _selected.add(id) : _selected.remove(id)),
            );
          },
        ),
      ],
    );
  }
}

class _SuggestionsTab extends StatelessWidget {
  const _SuggestionsTab({required this.company, required this.categories});
  final CompanyAccess company;
  final List<Json> categories;

  @override
  Widget build(BuildContext context) {
    final api = context.read<OperationApi>(), names = _names(categories);
    return AsyncView<List<Json>>(
      load: () => api.contributions(company.id),
      builder: (context, rows, reload) {
        Future<void> open([Json? row]) async {
          final sent = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (_) => ItemForm(
              title: row == null ? 'Sugerir item' : 'Ajustar sugestão',
              saveLabel: 'Enviar para análise',
              notice: row == null
                  ? 'Se aprovada, a sugestão fica visível para todas as oficinas. Não inclua preços nem dados de clientes.'
                  : 'Ajuste pedido: ${row['review_note']}',
              categories: categories,
              row: row,
              checkSimilar: true,
              onSave: (f) => api.submitContribution(company.id, row?['id'] as String?, f),
            ),
          );
          if (sent ?? false) await reload();
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (company.can('catalog.create'))
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: FilledButton.icon(
                  icon: const Icon(Icons.lightbulb_outline),
                  label: const Text('Sugerir item'),
                  onPressed: open,
                ),
              ),
            if (rows.isEmpty)
              const Text('Nenhuma sugestão enviada.', style: TextStyle(color: AppColors.muted))
            else
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final r in rows)
                      ListTile(
                        title: Text(r['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          [
                            itemSubtitle(r, names),
                            if ((r['review_note'] as String).isNotEmpty) 'Resposta: ${r['review_note']}',
                          ].join('\n'),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            StatusTag(_contribution[r['status']]!.$1, color: _contribution[r['status']]!.$2),
                            if (r['status'] == 'changes_requested' && company.can('catalog.create'))
                              TextButton(onPressed: () => open(r), child: const Text('Ajustar')),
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
