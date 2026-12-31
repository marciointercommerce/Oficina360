import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets.dart';
import '../auth/auth_pages.dart';

/// O link aparece uma única vez: o servidor guarda apenas o hash.
Future<void> showInviteLink(BuildContext context, String email, String token) {
  final link = redirectUrl('/convite?token=$token');
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      title: const Text('Convite criado'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Envie este link para $email. Ele vale por 7 dias e não será mostrado de novo.'),
            const SizedBox(height: 16),
            SelectableText(link, style: const TextStyle(fontSize: 13)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fechar')),
        FilledButton(
          onPressed: () => runAction(c, () => Clipboard.setData(ClipboardData(text: link)), success: 'Link copiado.'),
          child: const Text('Copiar link'),
        ),
      ],
    ),
  );
}
