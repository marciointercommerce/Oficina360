import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/session.dart';
import '../../core/widgets.dart';
import '../auth/auth_frame.dart';

const _items = [
  ('/', 'Início', Icons.space_dashboard_outlined),
  ('/os', 'Ordens de serviço', Icons.assignment_outlined),
  ('/clientes', 'Clientes', Icons.contacts_outlined),
  ('/catalogo', 'Catálogo', Icons.sell_outlined),
  ('/colaboradores', 'Colaboradores', Icons.engineering_outlined),
  ('/usuarios', 'Usuários', Icons.group_outlined),
  ('/perfis', 'Perfis de acesso', Icons.verified_user_outlined),
  ('/oficina', 'Dados da oficina', Icons.garage_outlined),
  ('/auditoria', 'Auditoria', Icons.history),
];

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.path, required this.child});
  final String path;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SessionController>();
    // Saída ou troca de oficina: retira a página antes que ela tente se redesenhar sem dados.
    if (s.data == null || (s.company == null && !platformPages.contains(path) && path != '/minha-conta')) {
      return const Scaffold();
    }
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final readOnly = !platformPages.contains(path) && path != '/minha-conta' && s.company?.access == 'read_only';
    final body = Column(
      children: [
        if (readOnly)
          const Notice('Assinatura vencida: a oficina está em modo somente leitura. Seus dados estão preservados.'),
        // A chave força recarregar tudo ao trocar de oficina.
        Expanded(
          child: KeyedSubtree(key: ValueKey('${s.company?.id}$path'), child: child),
        ),
      ],
    );
    final menu = _Menu(path: path, session: s, closeOnTap: !wide);
    if (wide) {
      return Scaffold(
        body: Row(
          children: [
            SizedBox(width: 248, child: menu),
            Expanded(child: body),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.graphite, foregroundColor: Colors.white, title: const Brand()),
      drawer: Drawer(width: 280, shape: const RoundedRectangleBorder(), child: menu),
      body: SafeArea(child: body),
    );
  }
}

class _Menu extends StatelessWidget {
  const _Menu({required this.path, required this.session, required this.closeOnTap});
  final String path;
  final SessionController session;
  final bool closeOnTap;

  @override
  Widget build(BuildContext context) {
    final c = session.company;
    Widget item(String to, String label, IconData icon) {
      final on = basePage(path) == to;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        child: ListTile(
          selected: on,
          selectedTileColor: AppColors.graphiteSoft,
          selectedColor: Colors.white,
          textColor: const Color(0xFFC6CCD6),
          iconColor: const Color(0xFFC6CCD6),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          leading: Icon(icon, size: 20, color: on ? const Color(0xFFFB923C) : null),
          title: Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
          dense: true,
          onTap: () {
            if (closeOnTap) Navigator.pop(context);
            context.go(to);
          },
        ),
      );
    }

    return Material(
      color: AppColors.graphite,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(padding: EdgeInsets.fromLTRB(28, 24, 28, 20), child: Brand()),
            if (c != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 0, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                          ),
                          Text(c.role, style: const TextStyle(color: Color(0xFFA3ABB8), fontSize: 12)),
                        ],
                      ),
                    ),
                    if (session.data!.companies.length > 1)
                      IconButton(
                        tooltip: 'Trocar de oficina',
                        color: Colors.white,
                        icon: const Icon(Icons.swap_horiz),
                        onPressed: () => session.selectCompany(null),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  if (c != null)
                    for (final (to, label, icon) in _items)
                      if (pagePermission[to] == null || c.can(pagePermission[to]!)) item(to, label, icon),
                  if (session.isPlatformAdmin) ...[
                    const Divider(color: AppColors.graphiteSoft, height: 24),
                    item('/plataforma', 'Plataforma', Icons.domain_outlined),
                    item('/catalogo-mestre', 'Catálogo mestre', Icons.library_books_outlined),
                  ],
                ],
              ),
            ),
            item('/minha-conta', 'Minha conta', Icons.person_outline),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}
