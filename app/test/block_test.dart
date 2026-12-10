import 'package:flutter_test/flutter_test.dart';
import 'package:lk_interra/services/cabinet_parser.dart';

// страница aaaprcn из дампа, токен заменён
const _page = """
<body><table class="b-content"><tbody><tr><td id="aaatds">
<b class="font-l">Долгосрочная блокировка</b><br>
<p>Данная блокировка предназначена для особых редких случаев, таких, например, как отпуск.<br> Ей можно пользоваться не чаще, чем раз в три месяца.<br> Время окончания тарифа в данном случае пересчитывается (к нему добавляются дни, проведённые в блоке).<br> Действующий тариф будет автоматически отключен, если продолжительность блокировки составит более двух месяцев.</p><br><form method="post" action="?login=x&amp;oper=prcn"><input type="hidden" name="sets" value="down"><input class="btn" type="submit" name="btn" value="заблокировать учётную запись"></form><br><br><h2><hr width="300" align="left">Краткосрочная блокировка</h2><hr width="300" align="left">Данной блокировкой можно пользоваться сколь угодно часто.<br> Её можно использовать, например, для родительского контроля.<br><b class="p">Время окончания тарифа при таком типе блокировки не пересчитывается.</b><br><form action="" method="post"><hr>для активации услуги нужно <input class="btn" type="submit" name="isms" value="получить код родительского контроля"> в смс</form>
</td></tr></tbody></table></body>""";

void main() {
  test('страница блокировки: два раздела, текст, кнопки с полями формы', () {
    final s = parseBlockPage(_page);
    expect(s.map((e) => e.title), ['Долгосрочная блокировка', 'Краткосрочная блокировка']);
    expect(s[0].lines.first, startsWith('Данная блокировка предназначена'));
    expect(s[0].lines.length, 4);
    expect(s[0].actions.single.label, 'заблокировать учётную запись');
    expect(s[0].actions.single.fields, {'sets': 'down', 'btn': 'заблокировать учётную запись'});
    expect(s[0].actions.single.needsCode, false);

    expect(s[1].warning, 'Время окончания тарифа при таком типе блокировки не пересчитывается.');
    expect(s[1].lines, contains('Её можно использовать, например, для родительского контроля.'));
    final sms = s[1].actions.single;
    expect(sms.label, 'получить код родительского контроля');
    expect(sms.fields, {'isms': 'получить код родительского контроля'});
    expect(sms.hint, 'для активации услуги нужно «получить код родительского контроля» в смс');
  });

  test('форма после запроса кода: поле smscd и кнопка «Отключить интернет»', () {
    const page = '<body><td id="aaatds"><h2>Краткосрочная блокировка</h2>Данной блокировкой можно пользоваться сколь угодно часто.<br>'
        '<form action="" method="post"></form><br><form action="" method="post"><input type="hidden" name="login" value="x"><input type="hidden" name="oper" value="prcn">'
        '<input type="hidden" name="ctm" value="1795787142"><input class="btn" type="submit" name="idw" value="Отключить интернет">'
        '<br><br>код родительского контроля из смс: <input type="text" name="smscd" id="smscd" size="5" maxlength="5" value="" required=""></form></td></body>';
    final a = parseBlockPage(page).single.actions.single;
    expect(a.label, 'Отключить интернет');
    expect(a.codeField, 'smscd');
    expect(a.codeLength, 5);
    expect(a.fields, {'login': 'x', 'oper': 'prcn', 'ctm': '1795787142', 'idw': 'Отключить интернет'});
    expect(a.hint, 'код родительского контроля из смс:');
  });

  // так биллинг отдаёт страницу входу из приложения с 05.12.2026: без кнопки
  // «получить код» и без поля smscd, сразу «Отключить интернет»
  test('вход из приложения: «Отключить интернет» без кода', () {
    const page = '<body><td id="aaatds"><b class="font-l">Долгосрочная блокировка</b><br><p>Данная блокировка предназначена для особых редких случаев, таких, например, как отпуск.</p><br>'
        '<form method="post" action="?login=x&amp;oper=prcn"><input type="hidden" name="sets" value="down"><input class="btn" type="submit" name="btn" value="заблокировать учётную запись"></form><br><br>'
        '<h2><hr width="300" align="left">Краткосрочная блокировка</h2><hr width="300" align="left">Данной блокировкой можно пользоваться сколь угодно часто.<br> Её можно использовать, например, для родительского контроля.<br>'
        '<b class="p">Время окончания тарифа при таком типе блокировки не пересчитывается.</b><br><br><form action="" method="post"><input type="hidden" name="login" value="x"><input type="hidden" name="oper" value="prcn">'
        '<input type="hidden" name="ctm" value="1796500752"><input class="btn" type="submit" name="idw" value="Отключить интернет">'
        '</form><br><br><br></td></body>';
    final s = parseBlockPage(page);
    expect(s.map((e) => e.title), ['Долгосрочная блокировка', 'Краткосрочная блокировка']);
    final off = s[1].actions.single;
    expect(off.label, 'Отключить интернет');
    expect(off.needsCode, false);
    expect(off.fields, {'login': 'x', 'oper': 'prcn', 'ctm': '1796500752', 'idw': 'Отключить интернет'});
  });

  test('форма с полем кода: поле находится, кнопка несёт свои поля', () {
    const reply = '<body><td id="aaatds"><b class="font-l">Краткосрочная блокировка</b><br>код отправлен<br>'
        '<form method="post"><input type="hidden" name="sets" value="pc"><input type="text" name="kod">'
        '<input type="submit" name="ok" value="применить"></form></td></body>';
    final a = parseBlockPage(reply).single.actions.single;
    expect(a.codeField, 'kod');
    expect(a.fields, {'sets': 'pc', 'ok': 'применить'});
    expect(newBlockLines(parseBlockPage(_page), parseBlockPage(reply)), ['код отправлен']);
  });

  test('неверный код: в ответе или в форме, остальное - принят', () {
    const wrong = '<body><td id="aaatds"><h2>Краткосрочная блокировка</h2>'
        '<form action="" method="post">неверный код<br><input type="text" name="smscd" maxlength="5">'
        '<input type="submit" name="idw" value="Отключить интернет"></form></td></body>';
    expect(blockCodeRejected(const [], parseBlockPage(wrong)), isTrue);
    expect(blockCodeRejected(const ['Неверный код родительского контроля'], const []), isTrue);
    expect(blockCodeRejected(const ['интернет отключён'], parseBlockPage(_page)), isFalse);
  });

  test('в текстах биллинга «блокировка» становится «приостановкой»', () {
    expect(softBlockWording('Краткосрочная блокировка'), 'Краткосрочная приостановка');
    expect(softBlockWording('Данной блокировкой можно пользоваться'), 'Данной приостановкой можно пользоваться');
    expect(softBlockWording('заблокировать учётную запись'), 'приостановить учётную запись');
    expect(softBlockWording('Учётная запись заблокирована'), 'Учётная запись приостановлена');
    expect(softBlockWording('дни, проведённые в блоке'), 'дни, проведённые на приостановке');
    expect(softBlockWording('Отключить интернет?'), 'Отключить интернет?');
  });
}
