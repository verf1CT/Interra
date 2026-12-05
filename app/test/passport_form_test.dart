import 'package:flutter_test/flutter_test.dart';
import 'package:lk_interra/services/cabinet_parser.dart';

// раздел тарифов у договора без паспорта: тексты как на сайте, имена полей
// настоящей формы пока не видели, поэтому разбор их не угадывает
const passportPage = '''
<body><td id="aaatds"> На этой странице вы можете заказать себе следующий тариф.<br><br>
Клиент: <span><b>Иванов Иван</b></span><br>
<font>Действующий тариф: <span><b>Нет тарифа</b></span></font><br><hr>
<font color="red">Не хватает учётных данных.</font><br>
Для выбора тарифа необходимо ввести паспортные данные.<br>
Даты и серия/номер паспорта вводятся в строгом соответствии с указанным шаблоном.<br>
<form action="" method="post"><input type="hidden" name="login" value="x"><input type="hidden" name="oper" value="tarif">
<table>
<tr><td>десять цифр, серия и номер паспорта СССС-НННННН:</td><td><input type="text" name="f1"></td></tr>
<tr><td>дата когда выдан паспорт ДД.ММ.ГГГГ:</td><td><input type="text" name="f2"></td></tr>
<tr><td>кем выдан паспорт:</td><td><input type="text" name="f3"></td></tr>
<tr><td>дата рождения абонента ДД.ММ.ГГГГ:</td><td><input type="text" name="f4"></td></tr>
</table>
<input type="checkbox" name="soglas"> с Соглашением о предоставлении услуг ознакомлен<br>
<input type="submit" class="btn" name="set" value="записать данные">
</form></td></body>''';

void main() {
  test('форма паспорта: подписи полей, тип ввода, галочка и пояснения', () {
    final f = parsePassportForm(passportPage)!;
    expect(f.inputs.map((e) => e.name), ['f1', 'f2', 'f3', 'f4']);
    expect(f.inputs.map((e) => e.kind), [
      PassportFieldKind.number,
      PassportFieldKind.date,
      PassportFieldKind.text,
      PassportFieldKind.date,
    ]);
    expect(f.inputs.first.label, 'десять цифр, серия и номер паспорта СССС-НННННН:');
    expect(f.agreeName, 'soglas');
    expect(f.agreeValue, 'on');
    expect(f.agreeLabel, 'с Соглашением о предоставлении услуг ознакомлен');
    expect(f.notes, [
      'Не хватает учётных данных.',
      'Для выбора тарифа необходимо ввести паспортные данные.',
      'Даты и серия/номер паспорта вводятся в строгом соответствии с указанным шаблоном.',
    ]);
    expect(f.script, 'aaatarif');
    expect(f.oper, 'tarif');
    expect(f.body({'f1': '1234-567890'}, agreed: true),
        {'login': 'x', 'oper': 'tarif', 'set': 'записать данные', 'f1': '1234-567890', 'soglas': 'on'});
  });

  test('форма в строку через <br> и action на другой раздел', () {
    const html = '<body><td id="aaatds">Для выбора тарифа необходимо ввести паспортные данные.<br>'
        '<form method="post" action="aaainfo?login=x&amp;oper=pasp">'
        'серия и номер паспорта: <input name="ps"><br>дата выдачи ДД.ММ.ГГГГ: <input type="text" name="pd"><br>'
        '<input type="submit" value="сохранить"></form></td></body>';
    final f = parsePassportForm(html)!;
    expect(f.inputs.map((e) => (e.name, e.kind)), [('ps', PassportFieldKind.number), ('pd', PassportFieldKind.date)]);
    expect(f.agreeName, isNull);
    expect(f.script, 'aaainfo');
    expect(f.oper, 'pasp');
  });

  test('обычный список тарифов и формы с одним полем - не форма паспорта', () {
    const tariffs = '<body><td id="aaatds">Действующий тариф: <b>Месяц 100М</b><hr>'
        '<a href="?login=x&amp;oper=tarif&amp;gro=18">100 мегабит</a></td></body>';
    expect(parsePassportForm(tariffs), isNull);
    const sms = '<body>паспорт<form><input type="text" name="smscd"></form></body>';
    expect(parsePassportForm(sms), isNull);
  });

  test('без групп тарифов, но с формой паспорта - каталог несёт форму', () {
    expect(parseTariffGroups(passportPage), isEmpty);
    final c = TariffCatalog(passport: parsePassportForm(passportPage));
    expect(c.withNext('x').passport, isNotNull);
  });
}
