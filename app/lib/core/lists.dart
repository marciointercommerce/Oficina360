import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import '../data/api.dart';
import '../data/operation_api.dart';
import 'errors.dart';

/// Lista com busca no servidor, espera ao digitar e "carregar mais".
class SearchList extends StatefulWidget {
  const SearchList({
    super.key,
    required this.label,
    required this.load,
    required this.itemBuilder,
    required this.empty,
    this.filters,
  });
  final String label, empty;
  final Widget? filters;
  final Future<List<Json>> Function(String search, int offset) load;
  final Widget Function(BuildContext context, Json row, VoidCallback reload) itemBuilder;

  @override
  State<SearchList> createState() => SearchListState();
}

class SearchListState extends State<SearchList> {
  final _search = TextEditingController();
  Timer? _wait;
  int _request = 0;
  List<Json> _rows = [];
  bool _loading = true, _more = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void dispose() {
    _wait?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> reload() => _load(0);

  Future<void> _load(int offset) async {
    final mine = ++_request; // respostas antigas são descartadas
    setState(() => _loading = true);
    try {
      final page = await widget.load(_search.text, offset);
      if (!mounted || mine != _request) return;
      setState(() {
        _rows = offset == 0 ? page : [..._rows, ...page];
        _more = page.length == OperationApi.pageSize;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (mounted && mine == _request) setState(() => (_error = e, _loading = false));
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        controller: _search,
        decoration: InputDecoration(labelText: widget.label, prefixIcon: const Icon(Icons.search)),
        onChanged: (_) {
          _wait?.cancel();
          _wait = Timer(const Duration(milliseconds: 350), reload);
        },
      ),
      if (widget.filters != null) Padding(padding: const EdgeInsets.only(top: 12), child: widget.filters),
      SizedBox(height: 16, child: _loading ? const Center(child: LinearProgressIndicator(minHeight: 2)) : null),
      if (_error != null)
        Column(
          children: [
            Text(friendlyError(_error!)),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: reload, child: const Text('Tentar novamente')),
          ],
        )
      else if (_rows.isEmpty && !_loading)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(
            _search.text.trim().isEmpty ? widget.empty : 'Nada encontrado para "${_search.text.trim()}".',
            style: const TextStyle(color: AppColors.muted),
          ),
        )
      else if (_rows.isNotEmpty)
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(children: [for (final r in _rows) widget.itemBuilder(context, r, reload)]),
        ),
      if (_more && _error == null)
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: OutlinedButton(
            onPressed: _loading ? null : () => _load(_rows.length),
            child: const Text('Carregar mais'),
          ),
        ),
    ],
  );
}

/// Campos em grade: três colunas no computador, uma no celular.
class FieldGrid extends StatelessWidget {
  const FieldGrid(this.fields, {super.key, this.columns = 3});
  final List<(int span, Widget child)> fields;
  final int columns;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final cols = box.maxWidth >= 560 ? columns : 1;
      final unit = (box.maxWidth - 16 * (cols - 1)) / cols;
      return Wrap(
        spacing: 16,
        runSpacing: 16,
        children: [
          for (final (span, child) in fields)
            SizedBox(width: cols == 1 ? unit : unit * span + 16 * (span - 1), child: child),
        ],
      );
    },
  );
}

/// Diálogo de formulário com largura e botões padronizados.
class FormDialog extends StatelessWidget {
  const FormDialog({super.key, required this.title, required this.child, required this.actions, this.width = 640});
  final String title;
  final Widget child;
  final List<Widget> actions;
  final double width;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(title),
    insetPadding: const EdgeInsets.all(16),
    content: SizedBox(
      width: width,
      child: SingleChildScrollView(
        child: Padding(padding: const EdgeInsets.only(top: 8), child: child),
      ),
    ),
    actions: actions,
  );
}

class Section extends StatelessWidget {
  const Section({super.key, required this.title, this.action, required this.child});
  final String title;
  final Widget? action;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 8,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                ?action,
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    ),
  );
}
