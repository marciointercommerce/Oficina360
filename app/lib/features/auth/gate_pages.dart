import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/session.dart';
import '../../core/validators.dart';
import '../../core/widgets.dart';
import 'auth_frame.dart';

class LoadingPage extends StatelessWidget {
  const LoadingPage({super.key});
  @override
  Widget build(BuildContext context) => const Scaffold(
    body: Center(child: CircularProgressIndicator(semanticsLabel: 'Carregando')),
  );
}

class ConnectionErrorPage extends StatelessWidget {
  const ConnectionErrorPage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.watch<SessionController>();
    return AuthFrame(
      title: 'Não foi possível carregar',
      subtitle: s.error,
      children: [
        BusyButton(label: 'Tentar novamente', onPressed: s.reload),
        TextButton(onPressed: s.signOut, child: const Text('Sair')),
      ],
    );
  }
}

class ChooseCompanyPage extends StatelessWidget {
  const ChooseCompanyPage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.watch<SessionController>();
    final companies = s.data?.companies ?? const [];
    return AuthFrame(
      title: companies.isEmpty ? 'Sua conta ainda não está em uma oficina' : 'Escolha a oficina',
      subtitle: companies.isEmpty ? 'Peça ao responsável um convite para ${s.email} e abra o link recebido.' : null,
      children: [
        for (final c in companies)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${Validators.formatCnpj(c.cnpj)} · ${c.role}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  final router = GoRouter.of(context);
                  await s.selectCompany(c.id);
                  router.go('/');
                },
              ),
            ),
          ),
        if (companies.isEmpty) BusyButton(label: 'Verificar novamente', onPressed: s.reload),
        TextButton(onPressed: s.signOut, child: const Text('Sair')),
      ],
    );
  }
}

class SuspendedPage extends StatelessWidget {
  const SuspendedPage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.watch<SessionController>();
    return AuthFrame(
      title: 'Acesso suspenso',
      subtitle:
          'O acesso de ${s.company?.name ?? 'sua oficina'} está suspenso. Seus dados continuam guardados. '
          'Fale com o suporte do Oficina 360 para reativar.',
      children: [
        BusyButton(label: 'Verificar novamente', onPressed: s.reload),
        if ((s.data?.companies.length ?? 0) > 1)
          TextButton(onPressed: () => s.selectCompany(null), child: const Text('Trocar de oficina')),
        TextButton(onPressed: s.signOut, child: const Text('Sair')),
      ],
    );
  }
}
