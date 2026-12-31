import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/session.dart';
import '../features/account/account_page.dart';
import '../features/audit/audit_page.dart';
import '../features/auth/auth_pages.dart';
import '../features/auth/gate_pages.dart';
import '../features/auth/invite_page.dart';
import '../features/catalog/catalog_page.dart';
import '../features/company/company_page.dart';
import '../features/customers/customers_page.dart';
import '../features/dashboard/dashboard_page.dart';
import '../features/employees/employees_page.dart';
import '../features/orders/order_list.dart';
import '../features/orders/order_page.dart';
import '../features/platform/master_catalog_page.dart';
import '../features/platform/platform_page.dart';
import '../features/shell/app_shell.dart';
import '../features/team/roles_page.dart';
import '../features/team/users_page.dart';

const _guest = {'/entrar', '/cadastro', '/recuperar-senha'};

/// Permissão exigida por página da oficina.
const pagePermission = {
  '/os': 'service_orders.view',
  '/clientes': 'customers.view',
  '/catalogo': 'catalog.view',
  '/colaboradores': 'employees.view',
  '/usuarios': 'users.view',
  '/perfis': 'users.view',
  '/oficina': 'company.view',
  '/auditoria': 'audit.view',
};

/// '/os/123' pertence à página '/os'.
String basePage(String path) => '/${path.split('/').elementAtOrNull(1) ?? ''}';

const platformPages = {'/plataforma', '/catalogo-mestre'};

/// Regra de navegação pura, para poder ser testada sem interface.
/// É conveniência de uso: o servidor recusa o acesso de qualquer forma.
String? resolveRedirect(SessionController s, String path, [String? from]) {
  switch (s.stage) {
    case SessionStage.loading:
      return path == '/carregando' ? null : '/carregando';
    case SessionStage.failed:
      return path == '/sem-conexao' ? null : '/sem-conexao';
    case SessionStage.recovering:
      return path == '/nova-senha' ? null : '/nova-senha';
    case SessionStage.signedOut:
      if (_guest.contains(path) || path == '/convite') return null;
      return '/entrar';
    case SessionStage.ready:
      if (path == '/convite' || path == '/minha-conta') return null;
      if (platformPages.contains(path)) return s.isPlatformAdmin ? null : '/';
      final c = s.company;
      if (c == null) {
        if (s.isPlatformAdmin && s.data!.companies.isEmpty) return '/plataforma';
        return path == '/escolher-oficina' ? null : '/escolher-oficina';
      }
      if (c.access == 'blocked') return path == '/suspensa' ? null : '/suspensa';
      final need = pagePermission[basePage(path)];
      if (need != null) return c.can(need) ? null : '/';
      return path == '/' || path == '/escolher-oficina' ? null : '/';
  }
}

GoRouter buildRouter(SessionController session) {
  // Endereço pedido antes de a sessão carregar (ex.: link de convite).
  Uri? pending;
  return GoRouter(
    refreshListenable: session,
    redirect: (context, state) {
      final path = state.uri.path;
      if (session.stage == SessionStage.loading && path != '/carregando') pending = state.uri;
      if (path == '/carregando' && session.stage != SessionStage.loading && pending != null) {
        final target = pending!;
        pending = null;
        return resolveRedirect(session, target.path) ?? target.toString();
      }
      return resolveRedirect(session, path);
    },
    routes: [
      GoRoute(path: '/carregando', builder: (_, _) => const LoadingPage()),
      GoRoute(path: '/sem-conexao', builder: (_, _) => const ConnectionErrorPage()),
      GoRoute(path: '/entrar', builder: (_, _) => const SignInPage()),
      GoRoute(path: '/cadastro', builder: (_, _) => const SignUpPage()),
      GoRoute(path: '/recuperar-senha', builder: (_, _) => const RecoverPage()),
      GoRoute(path: '/nova-senha', builder: (_, _) => const NewPasswordPage()),
      GoRoute(
        path: '/convite',
        builder: (_, s) => InvitePage(token: s.uri.queryParameters['token'] ?? ''),
      ),
      GoRoute(path: '/escolher-oficina', builder: (_, _) => const ChooseCompanyPage()),
      GoRoute(path: '/suspensa', builder: (_, _) => const SuspendedPage()),
      ShellRoute(
        builder: (_, state, child) => AppShell(path: state.uri.path, child: child),
        routes: [
          _page('/', const DashboardPage()),
          GoRoute(
            path: '/os',
            pageBuilder: (_, s) => NoTransitionPage(
              key: s.pageKey,
              child: OrdersPage(key: ValueKey('${s.uri}'), status: s.uri.queryParameters['situacao']),
            ),
          ),
          GoRoute(
            path: '/os/:id',
            pageBuilder: (_, s) => NoTransitionPage(
              key: s.pageKey,
              child: OrderPage(id: s.pathParameters['id']!),
            ),
          ),
          _page('/clientes', const CustomersPage()),
          GoRoute(
            path: '/clientes/:id',
            pageBuilder: (_, s) => NoTransitionPage(
              key: s.pageKey,
              child: CustomerPage(id: s.pathParameters['id']!),
            ),
          ),
          _page('/catalogo', const CatalogPage()),
          _page('/colaboradores', const EmployeesPage()),
          _page('/catalogo-mestre', const MasterCatalogPage()),
          _page('/usuarios', const UsersPage()),
          _page('/perfis', const RolesPage()),
          _page('/oficina', const CompanyPage()),
          _page('/auditoria', const AuditPage()),
          _page('/minha-conta', const AccountPage()),
          _page('/plataforma', const PlatformPage()),
        ],
      ),
    ],
  );
}

GoRoute _page(String path, Widget child) => GoRoute(
  path: path,
  pageBuilder: (_, s) => NoTransitionPage(key: s.pageKey, child: child),
);
