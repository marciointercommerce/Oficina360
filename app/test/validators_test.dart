import 'package:flutter_test/flutter_test.dart';
import 'package:oficina360/core/validators.dart';

void main() {
  test('CNPJ segue os mesmos casos testados no banco', () {
    expect(Validators.isCnpj('11.222.333/0001-81'), isTrue);
    expect(Validators.isCnpj('12.abc.345/01de-35'), isTrue);
    for (final s in ['11.222.333/0001-82', '00000000000000', '12ABC34501DE36', '123', '']) {
      expect(Validators.isCnpj(s), isFalse, reason: s);
    }
    expect(Validators.formatCnpj('12ABC34501DE35'), '12.ABC.345/01DE-35');
  });

  test('senha exige tamanho, letra e número', () {
    expect(Validators.password('curta1'), isNotNull);
    expect(Validators.password('somenteletras'), isNotNull);
    expect(Validators.password('SenhaForte123'), isNull);
  });
}
