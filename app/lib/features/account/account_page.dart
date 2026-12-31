import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/session.dart';
import '../../core/validators.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../auth/auth_pages.dart';

class AccountPage extends StatelessWidget {
  const AccountPage({super.key});

  @override
  Widget build(BuildContext context) => AsyncView<Json>(
    load: () => context.read<Api>().profile(),
    builder: (_, row, _) => _AccountForm(row: row),
  );
}

class _AccountForm extends StatefulWidget {
  const _AccountForm({required this.row});
  final Json row;
  @override
  State<_AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends State<_AccountForm> {
  final _profile = GlobalKey<FormState>(), _security = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.row['full_name'] as String?);
  late final _phone = TextEditingController(text: widget.row['phone'] as String?);
  final _password = TextEditingController();

  @override
  void dispose() {
    for (final c in [_name, _phone, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _section(String title, List<Widget> children) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final api = context.read<Api>(), session = context.read<SessionController>();
    return PageFrame(
      title: 'Minha conta',
      subtitle: session.email,
      children: [
        _section('Seus dados', [
          Form(
            key: _profile,
            child: Column(
              children: [
                TextFormField(
                  controller: _name,
                  maxLength: 120,
                  decoration: const InputDecoration(labelText: 'Nome completo', counterText: ''),
                  validator: Validators.required,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _phone,
                  maxLength: 20,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Telefone', counterText: ''),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          BusyButton(
            label: 'Salvar dados',
            onPressed: () async {
              if (!_profile.currentState!.validate()) return;
              await runAction(context, () async {
                await api.saveProfile(session.data!.userId, _name.text, _phone.text);
                await session.reload();
              }, success: 'Dados salvos.');
            },
          ),
        ]),
        const SizedBox(height: 16),
        _section('Senha', [
          Form(
            key: _security,
            child: PasswordField(
              controller: _password,
              label: 'Nova senha',
              hint: AutofillHints.newPassword,
              validator: Validators.password,
            ),
          ),
          const SizedBox(height: 16),
          BusyButton(
            label: 'Trocar senha',
            onPressed: () async {
              if (!_security.currentState!.validate()) return;
              final ok = await runAction(context, () async {
                await api.changePassword(_password.text);
                await api.signOutOthers();
              }, success: 'Senha alterada. Os outros aparelhos foram desconectados.');
              if (ok) _password.clear();
            },
          ),
        ]),
        const SizedBox(height: 24),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.logout),
            label: const Text('Sair'),
            onPressed: session.signOut,
          ),
        ),
      ],
    );
  }
}
