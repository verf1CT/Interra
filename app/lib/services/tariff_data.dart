import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as parser;

import '../utils/billing_math.dart';

/// группа тарифов со страницы aaatarif?oper=tarif, например «100 мегабит».
/// группа 0 - «Нет тарифа»: интернет выключен, абонплата не снимается
class TariffGroup {
  final String id;
  final String name;

  /// пояснение биллинга рядом с кнопкой группы
  final String? note;

  const TariffGroup({required this.id, required this.name, this.note});

  bool get isNoTariff => id == '0';
}

/// тариф внутри группы: «Месяц 100М (1200руб на 30 сут.)» и подсказка с описанием
class TariffOffer {
  final String name;
  final int? price;
  final int? days;

  /// строки описания из подсказки биллинга: подарок, экономия, скорость
  final List<String> details;

  /// «Стоимость в перерасчёте на месяц - 960 рублей»
  final int? perMonth;

  /// ссылка вида `?login=…&oper=tarif&gro=18&pack=3041`
  final String href;

  /// сколько биллинг советует доплатить, чтобы тариф можно было заказать.
  /// такой тариф он показывает серым и без ссылки
  final double? topUp;

  /// биллинг не даёт заказать тариф сейчас: показал его серым, без ссылки
  final bool locked;

  const TariffOffer({
    required this.name,
    this.price,
    this.days,
    this.details = const [],
    this.perMonth,
    this.href = '',
    this.topUp,
    this.locked = false,
  });

  String? get pack => RegExp(r'pack=(\d+)').firstMatch(href)?.group(1);

  bool get available => !locked;
}

class TariffCatalog {
  /// действующий тариф, null - «Нет тарифа»
  final String? current;
  final List<TariffGroup> groups;

  /// тарифы по id группы
  final Map<String, List<TariffOffer>> offers;

  /// заказанный на следующий период, со страницы договора; null - не заказан
  final String? next;

  /// вместо тарифов биллинг показал форму паспорта: без него тариф не выбрать
  final PassportForm? passport;

  const TariffCatalog({this.current, this.groups = const [], this.offers = const {}, this.next, this.passport});

  TariffCatalog withNext(String? name) =>
      TariffCatalog(current: current, groups: groups, offers: offers, next: name, passport: passport);

  /// длина периода тарифа в сутках по названию со страницы договора
  int? daysOf(String? name) {
    if (name == null) return null;
    String norm(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();
    final n = norm(name);
    for (final list in offers.values) {
      for (final o in list) {
        if (norm(o.name) == n) return o.days;
      }
    }
    return null;
  }
}

/// страница подтверждения тарифа (`…&gro=18&pack=3041`): «После окончания
/// действующего тарифа <дата>. Вы собираетесь переключиться на тариф…» и
/// форма с кнопками ДА/НЕТ. сам заход на страницу ничего не заказывает
class TariffOrderPage {
  /// когда закончится действующий тариф и включится выбранный
  final DateTime? switchAt;

  /// скрытые поля формы: login, oper, gro, pack
  final Map<String, String> form;

  const TariffOrderPage({this.switchAt, this.form = const {}});

  bool get canOrder => form.containsKey('pack');
}

TariffOrderPage? parseTariffOrderPage(String html) {
  final doc = parser.parse(html);
  final form = doc.querySelectorAll('form').where((f) => f.querySelector('input[name="pack"]') != null).firstOrNull;
  if (form == null) return null;
  final fields = <String, String>{
    for (final i in form.querySelectorAll('input[type="hidden"]'))
      if ((i.attributes['name'] ?? '').isNotEmpty) i.attributes['name']!: i.attributes['value'] ?? '',
  };
  final text = doc.body?.text ?? '';
  final m = RegExp(r'окончания\s+действующего\s+тарифа\s*([\d\-.: ]+)').firstMatch(text);
  return TariffOrderPage(switchAt: m == null ? null : parseBillingDate(m.group(1)!), form: fields);
}

/// биллинг принял выбор: «операция выбора тарифа прошла успешно, следить за
/// выполнением операций можно на вкладке Основная информация»
bool tariffOrderAccepted(String? html) {
  if (html == null) return false;
  return RegExp(r'выбора\s+тарифа\s+прошла\s+успешно', caseSensitive: false)
      .hasMatch(parser.parse(html).body?.text ?? '');
}

List<TariffGroup> parseTariffGroups(String html) {
  final doc = parser.parse(html);
  final out = <TariffGroup>[];
  final seen = <String>{};
  for (final a in doc.querySelectorAll('a[href]')) {
    final href = a.attributes['href'] ?? '';
    if (!href.contains('oper=tarif') || href.contains('pack=')) continue;
    final id = RegExp(r'gro=(\d+)').firstMatch(href)?.group(1);
    final name = a.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (id == null || name.isEmpty || !seen.add(id)) continue;
    final note = a.nextElementSibling?.localName == 'font'
        ? a.nextElementSibling!.text.replaceAll(RegExp(r'\s+'), ' ').trim()
        : '';
    out.add(TariffGroup(id: id, name: name, note: note.isEmpty ? null : note));
  }
  return out;
}

List<TariffOffer> parseTariffOffers(String html) {
  final doc = parser.parse(html);
  final out = <TariffOffer>[];
  // недоступный по балансу тариф биллинг рисует без href, но с той же подсказкой
  for (final a in doc.querySelectorAll('a')) {
    final href = a.attributes['href'] ?? '';
    final tip0 = a.attributes['onmouseover'] ?? '';
    if (!href.contains('pack=') && !(href.isEmpty && tip0.contains('tooltip.show'))) continue;
    final text = a.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    final m = RegExp(r'^(.*?)\s*\((\d+)\s*руб\S*\s+на\s+(\d+)\s*сут\S*\)$').firstMatch(text);
    final name = m?.group(1)?.trim() ?? text;
    if (name.isEmpty) continue;

    // tooltip.show("Описание тарифа:<br>Стоимость - 1200 рублей<br>...")
    // у недоступного к описанию приклеено `"+"<br><b class=r>недоступно для
    // заказа <br>рекомендуется доплатить 710.00руб.</b>`
    final tip = (RegExp(r'show\("(.*)"\)', dotAll: true).firstMatch(tip0)?.group(1) ?? '')
        .replaceAll('"+"', '');
    final topUp = RegExp(r'доплатить\s*([\d\s]+(?:[.,]\d+)?)', caseSensitive: false).firstMatch(tip)?.group(1);
    final lines = tip
        .split(RegExp(r'<br\s*/?>', caseSensitive: false))
        .map((e) => e.replaceAll(RegExp(r'<[^>]*>'), '').trim())
        .where((e) =>
            e.isNotEmpty &&
            !e.endsWith(':') &&
            e != name &&
            !RegExp(r'недоступно\s+для\s+заказа|доплатить', caseSensitive: false).hasMatch(e) &&
            // цену и так показываем крупно
            !RegExp(r'^Стоимость\s*-\s*\d+\s*руб', caseSensitive: false).hasMatch(e))
        .toList();
    final perMonth = RegExp(r'на\s+месяц\s*-\s*(\d+)', caseSensitive: false).firstMatch(tip)?.group(1);

    out.add(TariffOffer(
      name: name,
      price: int.tryParse(m?.group(2) ?? ''),
      days: int.tryParse(m?.group(3) ?? ''),
      details: lines,
      perMonth: int.tryParse(perMonth ?? ''),
      href: href,
      locked: !href.contains('pack='),
      topUp: topUp == null ? null : double.tryParse(topUp.replaceAll(RegExp(r'\s'), '').replaceAll(',', '.')),
    ));
  }
  return out;
}

/// что вводить в поле формы паспорта: от этого клавиатура, маска и проверка
enum PassportFieldKind { number, date, text }

class PassportField {
  final String name;

  /// подпись биллинга перед полем: «десять цифр, серия и номер паспорта СССС-НННННН:»
  final String label;
  final PassportFieldKind kind;

  const PassportField({required this.name, required this.label, required this.kind});
}

/// форма паспорта, которую биллинг показывает в разделе тарифов, пока у
/// договора нет паспортных данных (закон «О связи»). имена полей берём со
/// страницы как есть, поэтому разбор не зависит от вёрстки UTM5
class PassportForm {
  /// пояснения биллинга над формой: «Не хватает учётных данных…»
  final List<String> notes;
  final List<PassportField> inputs;

  /// на форме есть галочка согласия. у биллинга она без имени и только
  /// включает кнопку, поэтому в запрос уходит, лишь когда у неё есть name
  final bool agree;
  final String? agreeName;
  final String agreeLabel;
  final String agreeValue;

  /// скрытые поля и кнопка отправки
  final Map<String, String> fields;

  /// скрипт из action формы, по умолчанию сам раздел тарифов
  final String script;
  final String oper;

  const PassportForm({
    this.notes = const [],
    this.inputs = const [],
    this.agree = false,
    this.agreeName,
    this.agreeLabel = '',
    this.agreeValue = 'on',
    this.fields = const {},
    this.script = 'aaatarif',
    this.oper = 'tarif',
  });

  /// поля формы с введёнными значениями, как их отправил бы браузер
  Map<String, String> body(Map<String, String> values, {required bool agreed}) => {
        ...fields,
        ...values,
        if (agreeName != null && agreed) agreeName!: agreeValue,
      };
}

String _squash(String s) => s.replaceAll(' ', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

bool _isTextInput(dom.Element e) {
  if (e.localName == 'textarea') return true;
  if (e.localName != 'input') return false;
  final t = (e.attributes['type'] ?? 'text').toLowerCase();
  return t == 'text' || t == 'tel' || t == 'number' || t == 'date';
}

/// подпись без хвоста «:.» и « :», как их ставит биллинг
String _label(String s) => _squash(s).replaceAll(RegExp(r'[\s:.]+$'), '');

PassportFieldKind _kindOf(String label, dom.Element input) {
  // у биллинга подсказка в placeholder: «сссс-нннннн», «дд.мм.гггг»
  final l = '$label ${input.attributes['placeholder'] ?? ''}'.toLowerCase();
  if (l.contains('серия') || l.contains('номер паспорта') || l.contains('сссс')) return PassportFieldKind.number;
  if (l.contains('дд.мм') || l.startsWith('дата') || (input.attributes['name'] ?? '').toLowerCase().contains('date')) {
    return PassportFieldKind.date;
  }
  return PassportFieldKind.text;
}

const _blockTags = {'br', 'td', 'th', 'tr', 'p', 'div', 'li', 'table'};

/// форма паспорта на странице раздела. null - страница про другое (обычный
/// список тарифов): у формы должно быть хотя бы два текстовых поля и слово
/// «паспорт» на странице. [script] и [oper] - раздел, откуда страница: форма
/// с action="" отправляется туда же
PassportForm? parsePassportForm(String html, {String script = 'aaatarif', String oper = 'tarif'}) {
  final doc = parser.parse(html);
  final body = doc.body;
  if (body == null || !body.text.toLowerCase().contains('паспорт')) return null;
  final form = doc
      .querySelectorAll('form')
      .where((f) => f.querySelectorAll('input, textarea').where(_isTextInput).length >= 2)
      .firstOrNull;
  if (form == null) return null;

  // идём по узлам формы по порядку: текст перед полем - его подпись. так
  // подпись находится и в таблице (ячейка слева), и в строке через <br>
  final inputs = <PassportField>[];
  final fields = <String, String>{};
  var agree = false;
  String? agreeName;
  var agreeValue = 'on';
  var agreeLabel = '';
  var pending = StringBuffer();
  var afterAgree = false;
  void walk(dom.Node n) {
    if (n is dom.Text) {
      pending.write(n.text);
      return;
    }
    if (n is! dom.Element) return;
    final name = n.attributes['name'] ?? '';
    if (_isTextInput(n)) {
      if (name.isNotEmpty) {
        final label = _label(pending.toString());
        inputs.add(PassportField(name: name, label: label, kind: _kindOf(label, n)));
      }
      pending = StringBuffer();
      afterAgree = false;
      return;
    }
    if (n.localName == 'input') {
      final type = (n.attributes['type'] ?? '').toLowerCase();
      if (type == 'checkbox') {
        agree = true;
        agreeName = name.isEmpty ? null : name;
        agreeValue = n.attributes['value'] ?? 'on';
        agreeLabel = _label(pending.toString());
        // подпись может стоять и после галочки
        afterAgree = agreeLabel.isEmpty;
        pending = StringBuffer();
      } else if (type == 'hidden' && name.isNotEmpty) {
        fields[name] = n.attributes['value'] ?? '';
      } else if (type == 'submit' && name.isNotEmpty && !fields.containsKey(name)) {
        fields[name] = n.attributes['value'] ?? '';
      }
      return;
    }
    // ячейки и переносы разделяют слова, а <span> внутри «СССС-НННННН» - нет
    final block = _blockTags.contains(n.localName);
    if (block) pending.write(' ');
    for (final c in n.nodes) {
      walk(c);
    }
    if (block) pending.write(' ');
  }

  for (final c in form.nodes) {
    walk(c);
  }
  if (afterAgree) agreeLabel = _label(pending.toString());
  if (inputs.length < 2) return null;

  // пояснения - строки страницы вне формы, где речь о паспорте и данных
  final outside = (doc.querySelector('#aaatds') ?? body).clone(true);
  outside.querySelectorAll('form').forEach((f) => f.remove());
  final notes = outside.innerHtml
      .split(RegExp(r'<br\s*/?>|<hr[^>]*>|</p>|</div>|</h\d>', caseSensitive: false))
      .map((s) => _squash(parser.parseFragment(s).text ?? ''))
      .where((s) {
        final l = s.toLowerCase();
        return s.isNotEmpty && (l.contains('паспорт') || l.contains('учётн') || l.contains('учетн') || l.contains('шаблон'));
      })
      .toList();

  final action = (form.attributes['action'] ?? '').trim();
  final path = action.split('?').first.split('/').last;
  final query = action.contains('?') ? Uri.splitQueryString(action.split('?')[1].replaceAll('&amp;', '&')) : const <String, String>{};
  return PassportForm(
    notes: notes,
    inputs: inputs,
    agree: agree,
    agreeName: agreeName,
    agreeLabel: agreeLabel,
    agreeValue: agreeValue,
    fields: fields,
    script: path.isEmpty ? script : path,
    oper: fields['oper'] ?? query['oper'] ?? oper,
  );
}
