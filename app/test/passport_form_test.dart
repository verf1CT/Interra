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

// страница блокировки договора без паспорта из дампа 08.12.2026, токен заменён
const _realBlock = r"""
<body><table class="b-content"><tbody><tr><td id="aaatds">
<br><b class="p">Для перехода на страницу блокировки не хватает учётных данных.<br>Необходимо ввести паспортные данные.<br>Даты и серия/номер паспорта вводятся в строгом соответствии с указанным шаблоном<br></b><br>
<form action="" method="POST"><input type="hidden" name="login" value="x"><input type="hidden" name="oper" value="prcn"> десять цифр, серия и номер паспорта <span title="Серия">СССС</span>-<span title="Номер">НННННН</span>:. <input type="text" name="pasport" id="pasport" size="11" maxlength="11" placeholder="сссс-нннннн" pattern="\d{4}\D\d{6}" required="" value=""><br> дата когда выдан паспорт ДД.ММ.ГГГГ : <input type="text" name="paspwhod" id="paspwhod" size="11" maxlength="10" placeholder="дд.мм.гггг" pattern="\D*\d+\D\d+\D\d{4}\D*" required="" value=""><br> кем выдан паспорт : <input type="text" name="paspwhot" size="32" maxlength="250" required="" value=""><br> дата рождения абонента <span title="дату рождения заполнять обязательно">ДД.ММ.ГГГГ</span> :. <input type="text" name="paspbir" id="paspbir" size="11" maxlength="10" placeholder="дд.мм.гггг" pattern="\D*\d+\D\d+\D\d{4}\D*" required="" value=""><br>
<b>с <a href="https://pervouralsk.interra.ru/info/" target="_blank">Соглашением о предоставлении услуг</a> ознакомлен </b>
<input type="checkbox" onchange="if(this.checked){document.getElementById(&quot;set&quot;).disabled=false}else{document.getElementById(&quot;set&quot;).disabled=true}"><br><br>
<input id="set" class="btn" type="submit" name="set" value="записать данные" disabled=""></form><br><br>
</td></tr></tbody></table></body>""";

// раздел тарифов того же договора из дампа 08.12.2026: та же форма, oper=tarif
const _realTarif = r"""
<body><table class="b-content"><tbody><tr><td id="aaatds"> На этой странице вы можете заказать себе следующий тариф.<br><br>
<font size="-0"><iк>В течение действия тарифа можно выбрать следующий тарифный план, который вступит в силу сразу после завершения текущего.<br>
</iк></font><br><br>Клиент: <span><b>Иванов Иван</b></span> (ЧЕКИСТОВ 4-50 / x)<br>
<font>Действующий тариф: <span><b>Нет тарифа</b></span></font><br>
<br><b class="p">Не хватает учётных данных.<br>Для выбора тарифа необходимо ввести паспортные данные.<br>Даты и серия/номер паспорта вводятся в строгом соответствии с указанным шаблоном<br></b><br>
<form action="" method="POST"><input type="hidden" name="login" value="x"><input type="hidden" name="oper" value="tarif"> десять цифр, серия и номер паспорта <span title="Серия">СССС</span>-<span title="Номер">НННННН</span>: <input type="text" name="pasport" id="pasport" size="11" maxlength="11" placeholder="сссс-нннннн" pattern="\d{4}\D\d{6}" required="" value=""><br> дата когда выдан паспорт ДД.ММ.ГГГГ : <input type="text" name="paspwhod" id="paspwhod" size="11" maxlength="10" placeholder="дд.мм.гггг" pattern="\D*\d+\D\d+\D\d{4}\D*" required="" value=""><br> кем выдан паспорт : <input type="text" name="paspwhot" size="32" maxlength="250" required="" value=""><br> дата рождения абонента <span title="дату рождения заполнять обязательно">ДД.ММ.ГГГГ</span> : <input type="text" name="paspbir" id="paspbir" size="11" maxlength="10" placeholder="дд.мм.гггг" pattern="\D*\d+\D\d+\D\d{4}\D*" required="" value=""><br>
<b>с <a href="https://pervouralsk.interra.ru/info/" target="_blank">Соглашением о предоставлении услуг</a> ознакомлен </b><input type="checkbox" onchange="if(this.checked){document.getElementById(&quot;set&quot;).disabled=false}else{document.getElementById(&quot;set&quot;).disabled=true}"><br><br>
<input id="set" class="btn" type="submit" name="set" value="записать данные" disabled=""></form><br><br>
</td></tr></tbody></table></body>""";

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
    expect(f.inputs.first.label, 'десять цифр, серия и номер паспорта СССС-НННННН');
    expect(f.agree, isTrue);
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
  test('настоящая форма биллинга (aaaprcn): поля, подписи, галочка без имени', () {
    final f = parsePassportForm(_realBlock, script: 'aaaprcn', oper: 'prcn')!;
    expect(f.inputs.map((e) => (e.name, e.kind)), [
      ('pasport', PassportFieldKind.number),
      ('paspwhod', PassportFieldKind.date),
      ('paspwhot', PassportFieldKind.text),
      ('paspbir', PassportFieldKind.date),
    ]);
    expect(f.inputs.map((e) => e.label), [
      'десять цифр, серия и номер паспорта СССС-НННННН',
      'дата когда выдан паспорт ДД.ММ.ГГГГ',
      'кем выдан паспорт',
      'дата рождения абонента ДД.ММ.ГГГГ',
    ]);
    expect(f.notes, [
      'Для перехода на страницу блокировки не хватает учётных данных.',
      'Необходимо ввести паспортные данные.',
      'Даты и серия/номер паспорта вводятся в строгом соответствии с указанным шаблоном',
    ]);
    // галочка только включает кнопку на сайте, в запрос не идёт
    expect(f.agree, isTrue);
    expect(f.agreeName, isNull);
    expect(f.agreeLabel, 'с Соглашением о предоставлении услуг ознакомлен');
    expect(f.script, 'aaaprcn');
    expect(f.oper, 'prcn');
    expect(
        f.body({'pasport': '1234-567890', 'paspwhod': '01.02.2010', 'paspwhot': 'УФМС', 'paspbir': '03.04.1990'},
            agreed: true),
        {
          'login': 'x',
          'oper': 'prcn',
          'set': 'записать данные',
          'pasport': '1234-567890',
          'paspwhod': '01.02.2010',
          'paspwhot': 'УФМС',
          'paspbir': '03.04.1990',
        });
  });
  test('настоящий раздел тарифов без паспорта: групп нет, форма уходит в aaatarif', () {
    expect(parseTariffGroups(_realTarif), isEmpty);
    expect(CabinetParser.parseCurrentTariff(_realTarif), isNull);
    final f = parsePassportForm(_realTarif)!;
    expect(f.inputs.map((e) => e.name), ['pasport', 'paspwhod', 'paspwhot', 'paspbir']);
    expect(f.inputs.last.label, 'дата рождения абонента ДД.ММ.ГГГГ');
    expect(f.notes.first, 'Не хватает учётных данных.');
    expect((f.script, f.oper), ('aaatarif', 'tarif'));
    expect(f.fields, {'login': 'x', 'oper': 'tarif', 'set': 'записать данные'});
  });
}
