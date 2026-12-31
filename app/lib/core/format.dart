/// Dinheiro sempre em centavos inteiros; nunca double nas contas.
String money(int? cents) {
  if (cents == null) return 'Sem preço';
  final neg = cents < 0, v = cents.abs();
  final whole = (v ~/ 100).toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]}.');
  return '${neg ? '-' : ''}R\$ $whole,${(v % 100).toString().padLeft(2, '0')}';
}

/// Lê "1.234,56", "1234,56", "1234.56" ou "1234". Nulo se inválido.
int? parseMoney(String s) {
  var t = s.replaceAll(RegExp(r'[R$\s]'), '');
  if (t.contains(',')) {
    t = t.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(t)) {
    t = t.replaceAll('.', '');
  }
  final m = RegExp(r'^(\d{1,9})(?:\.(\d{1,2}))?$').firstMatch(t);
  if (m == null) return null;
  return int.parse(m[1]!) * 100 + int.parse((m[2] ?? '').padRight(2, '0'));
}

String moneyInput(int? cents) => cents == null ? '' : '${cents ~/ 100},${(cents % 100).toString().padLeft(2, '0')}';

/// Quantidade com até 3 casas, como texto decimal para o banco.
String? parseQuantity(String s) {
  final t = s.trim().replaceAll(',', '.');
  if (!RegExp(r'^\d{1,8}(\.\d{1,3})?$').hasMatch(t) || double.parse(t) <= 0) return null;
  return t;
}

String quantity(num q) => q == q.roundToDouble() ? q.toInt().toString() : q.toString().replaceAll('.', ',');

String digits(String s) => s.replaceAll(RegExp(r'\D'), '');

/// Mesma normalização de busca feita por app.fold no banco.
String fold(String s) {
  const from = 'áàâãäéèêëíìîïóòôõöúùûüçñ', to = 'aaaaaeeeeiiiiooooouuuucn';
  final b = StringBuffer();
  for (final c in s.toLowerCase().split('')) {
    final i = from.indexOf(c);
    b.write(i < 0 ? c : to[i]);
  }
  return b.toString();
}

const orderStatus = {
  'quote': 'Orçamento',
  'awaiting_approval': 'Aguardando aprovação',
  'approved': 'Aprovada',
  'waiting_parts': 'Aguardando peças',
  'in_progress': 'Em execução',
  'awaiting_check': 'Aguardando conferência',
  'finished': 'Finalizada',
  'delivered': 'Entregue',
  'canceled': 'Cancelada',
};
const closedStatuses = {'finished', 'delivered', 'canceled'};

const execStatus = {
  'pending': 'A fazer',
  'in_progress': 'Em execução',
  'done': 'Aguarda conferência',
  'rework': 'Devolvido para correção',
  'approved': 'Conferido',
};

const itemKinds = {'service': 'Serviço', 'part': 'Peça', 'product': 'Produto'};

const fuels = {
  'flex': 'Flex',
  'gasoline': 'Gasolina',
  'ethanol': 'Etanol',
  'diesel': 'Diesel',
  'cng': 'GNV',
  'hybrid': 'Híbrido',
  'electric': 'Elétrico',
  'other': 'Outro',
};

const approvalMethods = {'in_person': 'Pessoalmente', 'whatsapp': 'WhatsApp', 'phone': 'Telefone', 'email': 'E-mail'};
