import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/errors.dart';
import '../../core/session.dart';
import '../../core/validators.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import 'auth_frame.dart';

/// Endereço de retorno dos e-mails. No Android, o link abre o painel web.
String redirectUrl(String path) {
  const site = String.fromEnvironment('SITE_URL');
  return '${kIsWeb ? Uri.base.origin : site}$path';
}

const _gap = SizedBox(height: 16);

class SignInPage extends StatefulWidget {
  const SignInPage({super.key});
  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController(), _password = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _error = null);
    try {
      await context.read<Api>().signIn(_email.text, _password.text);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) => AuthFrame(
    title: 'Entrar',
    children: [
      if (_error != null) ...[Notice(_error!, color: Theme.of(context).colorScheme.error), _gap],
      Form(
        key: _form,
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _email,
                decoration: const InputDecoration(labelText: 'E-mail'),
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.username],
                validator: Validators.email,
              ),
              _gap,
              PasswordField(
                controller: _password,
                label: 'Senha',
                hint: AutofillHints.password,
                validator: (v) => (v ?? '').isEmpty ? 'Informe a senha.' : null,
                onSubmitted: _submit,
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => context.go('/recuperar-senha'),
                  child: const Text('Esqueci minha senha'),
                ),
              ),
              const SizedBox(height: 8),
              BusyButton(label: 'Entrar', onPressed: _submit),
            ],
          ),
        ),
      ),
      _gap,
      TextButton(onPressed: () => context.go('/cadastro'), child: const Text('Recebi um convite e não tenho conta')),
    ],
  );
}

class SignUpPage extends StatelessWidget {
  const SignUpPage({super.key});

  @override
  Widget build(BuildContext context) => AuthFrame(
    title: 'Criar conta',
    subtitle: 'Use o mesmo e-mail que recebeu o convite da oficina.',
    children: [
      const SignUpForm(returnPath: '/'),
      _gap,
      TextButton(onPressed: () => context.go('/entrar'), child: const Text('Já tenho conta')),
    ],
  );
}

class SignUpForm extends StatefulWidget {
  const SignUpForm({super.key, required this.returnPath, this.fixedEmail});
  final String returnPath;
  final String? fixedEmail;
  @override
  State<SignUpForm> createState() => _SignUpFormState();
}

class _SignUpFormState extends State<SignUpForm> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(), _password = TextEditingController();
  late final _email = TextEditingController(text: widget.fixedEmail);
  String? _error;
  bool _sent = false;

  @override
  void dispose() {
    for (final c in [_name, _password, _email]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _error = null);
    try {
      final pending = await context.read<Api>().signUp(
        _name.text,
        _email.text,
        _password.text,
        redirectUrl(widget.returnPath),
      );
      if (mounted) setState(() => _sent = pending);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_sent) {
      return Notice(
        'Enviamos um link de confirmação para ${_email.text.trim()}. Abra o e-mail neste mesmo navegador para continuar.',
        color: const Color(0xFF166534),
      );
    }
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) ...[Notice(_error!, color: Theme.of(context).colorScheme.error), _gap],
          TextFormField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Nome completo'),
            maxLength: 120,
            autofillHints: const [AutofillHints.name],
            validator: Validators.required,
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: _email,
            readOnly: widget.fixedEmail != null,
            decoration: const InputDecoration(labelText: 'E-mail'),
            keyboardType: TextInputType.emailAddress,
            validator: Validators.email,
          ),
          _gap,
          PasswordField(
            controller: _password,
            label: 'Crie uma senha',
            hint: AutofillHints.newPassword,
            validator: Validators.password,
            onSubmitted: _submit,
          ),
          const SizedBox(height: 24),
          BusyButton(label: 'Criar conta', onPressed: _submit),
        ],
      ),
    );
  }
}

class RecoverPage extends StatefulWidget {
  const RecoverPage({super.key});
  @override
  State<RecoverPage> createState() => _RecoverPageState();
}

class _RecoverPageState extends State<RecoverPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  bool _sent = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final ok = await runAction(context, () => context.read<Api>().sendRecovery(_email.text, redirectUrl('/')));
    if (ok && mounted) setState(() => _sent = true);
  }

  @override
  Widget build(BuildContext context) => AuthFrame(
    title: 'Recuperar senha',
    subtitle: 'Enviaremos um link para você criar uma nova senha.',
    children: [
      if (_sent)
        // Não revela se o e-mail existe.
        const Notice('Se houver uma conta com este e-mail, o link chegará em instantes.', color: Color(0xFF166534))
      else
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _email,
                decoration: const InputDecoration(labelText: 'E-mail'),
                keyboardType: TextInputType.emailAddress,
                validator: Validators.email,
              ),
              _gap,
              BusyButton(label: 'Enviar link', onPressed: _submit),
            ],
          ),
        ),
      _gap,
      TextButton(onPressed: () => context.go('/entrar'), child: const Text('Voltar para o login')),
    ],
  );
}

class NewPasswordPage extends StatefulWidget {
  const NewPasswordPage({super.key});
  @override
  State<NewPasswordPage> createState() => _NewPasswordPageState();
}

class _NewPasswordPageState extends State<NewPasswordPage> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final api = context.read<Api>(), session = context.read<SessionController>();
    await runAction(context, () async {
      await api.changePassword(_password.text);
      await api.signOutOthers();
      await session.finishRecovery();
    }, success: 'Senha alterada.');
  }

  @override
  Widget build(BuildContext context) => AuthFrame(
    title: 'Nova senha',
    subtitle: 'Ao salvar, os outros aparelhos conectados serão desconectados.',
    children: [
      Form(
        key: _form,
        child: PasswordField(
          controller: _password,
          label: 'Nova senha',
          hint: AutofillHints.newPassword,
          validator: Validators.password,
          onSubmitted: _submit,
        ),
      ),
      const SizedBox(height: 24),
      BusyButton(label: 'Salvar nova senha', onPressed: _submit),
    ],
  );
}

class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    required this.hint,
    required this.validator,
    this.onSubmitted,
  });
  final TextEditingController controller;
  final String label, hint;
  final String? Function(String?) validator;
  final VoidCallback? onSubmitted;
  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: widget.controller,
    obscureText: _hidden,
    autofillHints: [widget.hint],
    validator: widget.validator,
    onFieldSubmitted: (_) => widget.onSubmitted?.call(),
    decoration: InputDecoration(
      labelText: widget.label,
      suffixIcon: IconButton(
        tooltip: _hidden ? 'Mostrar senha' : 'Ocultar senha',
        icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
        onPressed: () => setState(() => _hidden = !_hidden),
      ),
    ),
  );
}
