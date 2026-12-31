import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/errors.dart';
import '../../core/session.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import 'auth_frame.dart';
import 'auth_pages.dart';

class InvitePage extends StatefulWidget {
  const InvitePage({super.key, required this.token});
  final String token;
  @override
  State<InvitePage> createState() => _InvitePageState();
}

class _InvitePageState extends State<InvitePage> {
  bool _hasAccount = false;
  String? _loginError;
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _accept() async {
    final api = context.read<Api>(), session = context.read<SessionController>(), router = GoRouter.of(context);
    await runAction(context, () async {
      final id = await api.acceptInvitation(widget.token);
      await session.reload();
      await session.selectCompany(id);
      router.go('/');
    }, success: 'Convite aceito.');
  }

  Future<void> _login(String email) async {
    setState(() => _loginError = null);
    try {
      await context.read<Api>().signIn(email, _password.text);
    } catch (e) {
      if (mounted) setState(() => _loginError = friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    return Scaffold(
      body: AsyncView<Json?>(
        load: () => context.read<Api>().invitationPreview(widget.token),
        builder: (context, invite, _) {
          if (invite == null) {
            return AuthFrame(
              title: 'Convite indisponível',
              subtitle: 'O link expirou, foi cancelado ou já foi usado. Peça um novo convite à oficina.',
              children: [OutlinedButton(onPressed: () => context.go('/'), child: const Text('Ir para o início'))],
            );
          }
          final email = invite['email'] as String;
          final signedIn = session.stage == SessionStage.ready;
          return AuthFrame(
            title: invite['company_name'] as String,
            subtitle: 'Convite para $email, como ${invite['role_name']}.',
            children: [
              if (signedIn && session.email.toLowerCase() == email)
                BusyButton(label: 'Aceitar convite', onPressed: _accept)
              else if (signedIn) ...[
                Notice('Você entrou como ${session.email}, mas o convite é para $email.'),
                const SizedBox(height: 16),
                OutlinedButton(onPressed: session.signOut, child: const Text('Entrar com outra conta')),
              ] else if (_hasAccount) ...[
                if (_loginError != null) ...[
                  Notice(_loginError!, color: Theme.of(context).colorScheme.error),
                  const SizedBox(height: 16),
                ],
                PasswordField(
                  controller: _password,
                  label: 'Senha',
                  hint: AutofillHints.password,
                  validator: (_) => null,
                  onSubmitted: () => _login(email),
                ),
                const SizedBox(height: 16),
                BusyButton(label: 'Entrar', onPressed: () => _login(email)),
                TextButton(onPressed: () => setState(() => _hasAccount = false), child: const Text('Não tenho conta')),
              ] else ...[
                SignUpForm(returnPath: '/convite?token=${Uri.encodeQueryComponent(widget.token)}', fixedEmail: email),
                const SizedBox(height: 8),
                TextButton(onPressed: () => setState(() => _hasAccount = true), child: const Text('Já tenho conta')),
              ],
            ],
          );
        },
      ),
    );
  }
}
