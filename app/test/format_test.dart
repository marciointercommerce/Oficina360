import 'package:flutter_test/flutter_test.dart';
import 'package:oficina360/core/format.dart';
import 'package:oficina360/core/validators.dart';

void main() {
  test('dinheiro: leitura e escrita em centavos', () {
    expect(money(123456789), r'R$ 1.234.567,89');
    expect(money(5), r'R$ 0,05');
    for (final (s, v) in [('1.234,56', 123456), ('1234,5', 123450), ('1234.56', 123456), ('1.234', 123400), ('0', 0)]) {
      expect(parseMoney(s), v, reason: s);
      expect(parseMoney(moneyInput(v)), v);
    }
    for (final s in ['', 'abc', '-5', '1,234', '1,2,3']) {
      expect(parseMoney(s), isNull, reason: s);
    }
  });

  test('quantidade: até três casas, maior que zero', () {
    expect(parseQuantity('2,5'), '2.5');
    expect(quantity(2.5), '2,5');
    expect(quantity(3.0), '3');
    for (final s in ['0', '-1', '1,2345', 'x']) {
      expect(parseQuantity(s), isNull, reason: s);
    }
  });

  test('CPF, placa e busca sem acento seguem as regras do banco', () {
    expect(Validators.isCpf('529.982.247-25'), isTrue);
    expect(Validators.isCpf('52998224724'), isFalse);
    expect(Validators.isCpf('11111111111'), isFalse);
    expect(Validators.plate('abc-1d23'), isNull);
    expect(Validators.plate('ABC1234'), isNull);
    expect(Validators.plate('AB12345'), isNotNull);
    expect(fold('João Conceição'), 'joao conceicao');
  });
}
