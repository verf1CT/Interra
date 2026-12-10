import 'package:flutter_test/flutter_test.dart';
import 'package:lk_interra/services/cabinet_parser.dart';
import 'package:lk_interra/utils/billing_math.dart';

// страница договора на краткосрочной приостановке (дамп, данные заменены):
// в строке «Клиент» красный статус, фио отдельной строкой ниже
const _page = '''
<body><table class="b-content"><tbody><tr><td id="aaatds">
<a href="aaaprcn?login=x&amp;oper=prcn">Перейти на страницу блокировки</a><br><br><table class="b-account"><thead><tr><th width="40%"></th><th width="60%"></th></tr></thead><tbody><tr><td align="right"><b>Учётная запись&nbsp;</b></td><td>&nbsp;<b>100000test</b></td></tr>
<tr><td align="right"><b>Электронный счёт&nbsp;</b></td><td>&nbsp;<font size="+0"><b><span>200000</span></b></font></td></tr>
<tr><td align="right"><b>Клиент&nbsp;</b></td><td>&nbsp; <b class="r"><br>Краткосрочная блокировка</b>
</td></tr>
<tr><td align="right"><b>ФИО&nbsp;</b></td><td>&nbsp;Иванов Иван Иванович</td></tr>
<tr><td align="right"><b>Адрес&nbsp;</b></td><td>&nbsp;ЛЕНИНА 1-1</td></tr>
<tr><td align="right"><b><b>Баланс</b>&nbsp;</b></td><td>&nbsp;<font size="+0"><b><span>8800.00 руб.</span></b></font></td></tr>
<tr><td align="right"><b><b>Действующий тариф</b>&nbsp;</b></td><td>&nbsp;<b><span>Месяц 100М</span></b></td></tr>
</tbody></table></td></tr></tbody></table></body>
''';

void main() {
  test('приостановленная учётка: имя из строки ФИО, статус отдельно', () {
    final d = CabinetParser.parseCabinetHtml(_page);
    expect(d.fullName, 'Иванов Иван Иванович');
    expect(firstName(d.fullName), 'Иван');
    expect(d.suspended, 'Краткосрочная блокировка');
    expect(d.account, '200000');
    expect(d.balance, 8800.0);
  });

  test('обычная учётка: статуса приостановки нет', () {
    final d = CabinetParser.parseCabinetHtml(_page.replaceAll(
        '<b class="r"><br>Краткосрочная блокировка</b>', 'Иванов Иван Иванович'));
    expect(d.suspended, isNull);
    expect(d.fullName, 'Иванов Иван Иванович');
  });
}
