import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import 'errors.dart';

/// Carrega dados mostrando os estados de espera, erro (com nova tentativa) e conteúdo.
class AsyncView<T> extends StatefulWidget {
  const AsyncView({super.key, required this.load, required this.builder});
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, Future<void> Function() reload) builder;

  @override
  State<AsyncView<T>> createState() => _AsyncViewState<T>();
}

class _AsyncViewState<T> extends State<AsyncView<T>> {
  T? _data;
  Object? _error;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await widget.load();
      if (mounted) setState(() => (_data = d, _loaded = true, _error = null));
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          children: [
            const Icon(Icons.cloud_off_outlined, size: 40, color: AppColors.muted),
            const SizedBox(height: 12),
            Text(friendlyError(_error!), textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () {
                setState(() => _error = null);
                _load();
              },
              child: const Text('Tentar novamente'),
            ),
          ],
        ),
      );
    }
    if (!_loaded) {
      return const Padding(
        padding: EdgeInsets.all(48),
        child: Center(child: CircularProgressIndicator(semanticsLabel: 'Carregando')),
      );
    }
    return widget.builder(context, _data as T, _load);
  }
}

/// Moldura padrão das páginas internas.
class PageFrame extends StatelessWidget {
  const PageFrame({super.key, required this.title, this.subtitle, this.action, required this.children});
  final String title;
  final String? subtitle;
  final Widget? action;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 700;
    final text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: EdgeInsets.all(wide ? 32 : 16),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 16,
                runSpacing: 12,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(title, style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                      ),
                      if (subtitle != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(subtitle!, style: const TextStyle(color: AppColors.muted)),
                        ),
                    ],
                  ),
                  ?action,
                ],
              ),
              const SizedBox(height: 24),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

class StatusTag extends StatelessWidget {
  const StatusTag(this.label, {super.key, this.color = AppColors.muted});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: color.withValues(alpha: .1), borderRadius: BorderRadius.circular(6)),
    child: Text(
      label,
      style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700),
    ),
  );
}

class Notice extends StatelessWidget {
  const Notice(this.message, {super.key, this.color = AppColors.warn});
  final String message;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: color.withValues(alpha: .08), borderRadius: BorderRadius.circular(8)),
    child: Text(
      message,
      style: TextStyle(color: color, fontWeight: FontWeight.w500),
    ),
  );
}

/// Botão que fica ocupado durante a ação, evitando envio duplicado.
class BusyButton extends StatefulWidget {
  const BusyButton({super.key, required this.label, required this.onPressed});
  final String label;
  final Future<void> Function()? onPressed;

  @override
  State<BusyButton> createState() => _BusyButtonState();
}

class _BusyButtonState extends State<BusyButton> {
  bool _busy = false;

  Future<void> _run() async {
    setState(() => _busy = true);
    try {
      await widget.onPressed!();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: _busy || widget.onPressed == null ? null : _run,
    child: _busy
        ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
        : Text(widget.label),
  );
}

OverlayEntry? _toast;

/// Aviso temporário acima de tudo, inclusive de diálogos abertos (um SnackBar
/// ficaria escurecido atrás deles e invisível a leitores de tela).
void showToast(OverlayState overlay, String message, {bool error = false}) {
  _toast?.remove();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => Positioned(
      left: 16,
      right: 16,
      bottom: 24,
      child: SafeArea(
        child: Center(
          child: Semantics(
            liveRegion: true,
            child: Material(
              color: error ? AppColors.danger : AppColors.graphite,
              borderRadius: BorderRadius.circular(8),
              elevation: 4,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 480),
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                child: Text(message, style: const TextStyle(color: Colors.white)),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  _toast = entry;
  overlay.insert(entry);
  Timer(Duration(seconds: error ? 6 : 3), () {
    if (_toast != entry) return;
    _toast = null;
    entry.remove();
  });
}

/// Executa uma ação avisando sucesso ou erro. Devolve se deu certo.
Future<bool> runAction(BuildContext context, Future<void> Function() action, {String? success}) async {
  final overlay = Overlay.of(context, rootOverlay: true);
  try {
    await action();
    if (success != null && overlay.mounted) showToast(overlay, success);
    return true;
  } catch (e) {
    if (overlay.mounted) showToast(overlay, friendlyError(e), error: true);
    return false;
  }
}

Future<bool> confirm(BuildContext context, String title, String message, String action) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: Text(message)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Voltar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(action)),
        ],
      ),
    ) ??
    false;

String formatDate(DateTime d) {
  final l = d.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.day)}/${two(l.month)}/${l.year}';
}

String formatDateTime(DateTime d) {
  final l = d.toLocal();
  return '${formatDate(d)} ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}
