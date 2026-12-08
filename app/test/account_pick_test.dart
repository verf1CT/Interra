import 'package:flutter_test/flutter_test.dart';
import 'package:lk_interra/services/cabinet_parser.dart';

// страница выбора договора, как её отдаёт биллинг после cmd=open (токены заменены)
const _list = '''
<body><div class="main"><table class="b-content"><tbody><tr><td id="aaatds">
<div class="nav-mobile-1">
<br><hr width="75%"><a href="aaainfo?login=a.111111.222">Иванов Иван Иванович</a><br>хвойная (молодежный) 5-<hr width="75%"><a href="aaainfo?login=a.333333.444">Петров Пётр Петрович</a><br>трубников 24-1<hr width="75%"></div>
</td></tr></tbody></table></div>
</body>
''';

void main() {
  group('список договоров', () {
    test('фио из ссылки, адрес - текстом после неё', () {
      final accounts = CabinetParser.parseCabinetHtml(_list).accounts;
      expect(accounts.map((a) => a.name), ['Иванов Иван Иванович', 'Петров Пётр Петрович']);
      expect(accounts.map((a) => a.address), ['хвойная (молодежный) 5-', 'трубников 24-1']);
    });
  });

  group('запоминание выбранного счёта', () {
    const a = AccountOption(name: 'Иванов Иван', address: 'Ленина 1', loginUrl: 'x1');
    const b = AccountOption(name: 'Петров Пётр', address: 'Мира 2', loginUrl: 'x2');

    test('ключ не зависит от одноразовой ссылки', () {
      final key = CabinetParser.accountKeyOf([a, b], b);
      const fresh = AccountOption(name: 'Петров  Пётр', address: 'мира 2', loginUrl: 'new');
      expect(CabinetParser.pickAccount([a, fresh], key), same(fresh));
    });

    test('без сохранённого выбора - null, чтобы спросить', () {
      expect(CabinetParser.pickAccount([a, b], null), isNull);
      expect(CabinetParser.pickAccount([a, b], ''), isNull);
    });

    test('адрес поправили - находим по фио, если оно одно', () {
      final key = CabinetParser.accountKeyOf([a, b], b);
      const moved = AccountOption(name: 'Петров Пётр', address: 'Мира 2, кв. 5', loginUrl: 'x3');
      expect(CabinetParser.pickAccount([a, moved], key), same(moved));
    });

    test('чужой номер - выбора нет', () {
      final key = CabinetParser.accountKeyOf([a, b], b);
      const c = AccountOption(name: 'Сидоров', address: 'Мира 2', loginUrl: 'x4');
      expect(CabinetParser.pickAccount([a, c], key), isNull);
    });

    test('тёзки по одному адресу различаются порядком', () {
      const twin1 = AccountOption(name: 'Иванов Иван', address: 'Ленина 1', loginUrl: 't1');
      const twin2 = AccountOption(name: 'Иванов Иван', address: 'Ленина 1', loginUrl: 't2');
      final key = CabinetParser.accountKeyOf([twin1, twin2], twin2);
      const fresh1 = AccountOption(name: 'Иванов Иван', address: 'Ленина 1', loginUrl: 'n1');
      const fresh2 = AccountOption(name: 'Иванов Иван', address: 'Ленина 1', loginUrl: 'n2');
      expect(CabinetParser.pickAccount([fresh1, fresh2], key), same(fresh2));
    });
  });
}
