import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/theme.dart';
import '../../core/lists.dart';
import '../../core/session.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/operation_api.dart';
import '../catalog/item_form.dart';

/// Administração central: análise das sugestões e manutenção do catálogo mestre.
class MasterCatalogPage extends StatefulWidget {
  const MasterCatalogPage({super.key});
  @override
  State<MasterCatalogPage> createState() => _MasterCatalogPageState();
}

class _MasterCatalogPageState extends State<MasterCatalogPage> {
  final _list = GlobalKey<SearchListState>();
  String? _kind;

  @override
  Widget build(BuildContext context) {
    final api = context.read<OperationApi>();
    final can = context.watch<SessionController>().data?.platformRole != 'support';
    return AsyncView<(List<Json>, List<Json>)>(
      load: () => (api.categories(), api.pendingContributions()).wait,
      builder: (context, d, reload) {
        final (categories, pending) = d;
        final names = {for (final c in categories) c['code'] as String: c['name'] as String};
        Future<void> edit([Json? row]) async {
          final saved = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (_) => ItemForm(
              title: row == null ? 'Novo item do catálogo mestre' : 'Editar item do catálogo mestre',
              categories: categories,
              row: row,
              checkSimilar: row == null,
              onSave: (f) => api.saveMaster(row, f, status: row?['status'] as String? ?? 'active'),
            ),
          );
          if (saved ?? false) await _list.currentState?.reload();
        }

        return PageFrame(
          title: 'Catálogo mestre',
          subtitle: 'Compartilhado com todas as oficinas, sempre sem preços.',
          action: can
              ? FilledButton.icon(icon: const Icon(Icons.add), label: const Text('Novo item'), onPressed: edit)
              : null,
          children: [
            Section(
              title: 'Sugestões para analisar (${pending.length})',
              child: pending.isEmpty
                  ? const Text('Nenhuma sugestão pendente.', style: TextStyle(color: AppColors.muted))
                  : Column(
                      children: [
                        for (final r in pending)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(r['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text(
                              '${itemSubtitle(r, names)}\n${(r['companies'] as Json?)?['trade_name'] ?? ''}',
                            ),
                            trailing: can
                                ? OutlinedButton(
                                    onPressed: () async {
                                      final done = await showDialog<bool>(
                                        context: context,
                                        builder: (_) => _ReviewDialog(r, names),
                                      );
                                      if (done ?? false) {
                                        await reload();
                                        await _list.currentState?.reload();
                                      }
                                    },
                                    child: const Text('Analisar'),
                                  )
                                : null,
                          ),
                      ],
                    ),
            ),
            SearchList(
              key: _list,
              label: 'Buscar no catálogo mestre',
              empty: 'Nenhum item.',
              filters: KindFilter(
                value: _kind,
                onChanged: (v) {
                  setState(() => _kind = v);
                  _list.currentState?.reload();
                },
              ),
              load: (s, o) => api.masterItems(s, offset: o, kind: _kind),
              itemBuilder: (context, r, reloadList) {
                final archived = r['status'] == 'archived';
                return ListTile(
                  title: Text(r['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${itemSubtitle(r, names)} · versão ${r['version']}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (archived) const StatusTag('Arquivado'),
                      if (can) ...[
                        IconButton(
                          tooltip: 'Editar item',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => edit(r),
                        ),
                        IconButton(
                          tooltip: archived ? 'Reativar item' : 'Arquivar item',
                          icon: Icon(archived ? Icons.unarchive_outlined : Icons.archive_outlined),
                          onPressed: () async {
                            await runAction(
                              context,
                              () => api.saveMaster(r, r, status: archived ? 'active' : 'archived'),
                              success: 'Item atualizado.',
                            );
                            reloadList();
                          },
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }
}

class _ReviewDialog extends StatefulWidget {
  const _ReviewDialog(this.row, this.categories);
  final Json row;
  final Map<String, String> categories;
  @override
  State<_ReviewDialog> createState() => _ReviewDialogState();
}

class _ReviewDialogState extends State<_ReviewDialog> {
  final _note = TextEditingController();
  String? _existing;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _decide(String decision) async {
    final ok = await runAction(
      context,
      () => context.read<OperationApi>().review(widget.row['id'] as String, decision, _note.text, _existing),
      success: 'Análise registrada.',
    );
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.row;
    return FormDialog(
      title: r['name'] as String,
      width: 560,
      actions: [
        TextButton(onPressed: () => _decide('rejected'), child: const Text('Recusar')),
        TextButton(onPressed: () => _decide('changes_requested'), child: const Text('Pedir ajustes')),
        BusyButton(label: 'Aprovar', onPressed: () => _decide('approved')),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(itemSubtitle(r, widget.categories)),
          for (final k in ['description', 'procedure'])
            if ((r[k] as String).isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 12), child: Text(r[k] as String)),
          const SizedBox(height: 16),
          AsyncView<List<Json>>(
            load: () => context.read<OperationApi>().similar(r['name'] as String),
            builder: (context, similar, _) => similar.isEmpty
                ? const Text('Nenhum item parecido no catálogo mestre.')
                : DropdownButtonFormField<String?>(
                    initialValue: _existing,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Itens parecidos encontrados'),
                    items: [
                      const DropdownMenuItem(child: Text('Nenhum é igual: criar item novo')),
                      for (final s in similar)
                        DropdownMenuItem(value: s['id'] as String, child: Text('Usar o existente: ${s['name']}')),
                    ],
                    onChanged: (v) => _existing = v,
                  ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _note,
            maxLength: 1000,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Resposta para a oficina'),
          ),
        ],
      ),
    );
  }
}
