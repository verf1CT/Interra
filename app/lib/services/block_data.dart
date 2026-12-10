import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as parser;

/// кнопка формы со страницы блокировки aaaprcn: «заблокировать учётную
/// запись», «получить код родительского контроля» и те, что биллинг покажет
/// в других состояниях (снять блок, ввести код). нажатие отправляет форму как браузер
class BlockAction {
  final String label;

  /// скрытые поля формы и имя/значение самой кнопки
  final Map<String, String> fields;

  /// поле для кода из sms, если форма его просит
  final String? codeField;

  /// длина кода из атрибута maxlength поля: у родительского контроля 5 цифр
  final int? codeLength;

  /// текст формы вокруг кнопки: «для активации услуги нужно … в смс»
  final String? hint;

  /// номер формы на странице: кнопки одной формы рисуются вместе, с общим текстом и полем
  final int form;

  const BlockAction({
    required this.label,
    this.fields = const {},
    this.codeField,
    this.codeLength,
    this.hint,
    this.form = 0,
  });

  bool get needsCode => codeField != null;
}

/// кусок страницы под своим заголовком: «Долгосрочная блокировка» и т.п.
class BlockSection {
  final String title;
  final List<String> lines;

  /// строка, которую биллинг выделил красным
  final String? warning;
  final List<BlockAction> actions;

  const BlockSection({required this.title, this.lines = const [], this.warning, this.actions = const []});
}

List<BlockSection> parseBlockPage(String html) {
  final doc = parser.parse(html);
  final root = doc.querySelector('#aaatds') ?? doc.body;
  if (root == null) return const [];

  final sections = <BlockSection>[];
  var title = '';
  var lines = <String>[];
  String? warning;
  var actions = <BlockAction>[];
  final buf = StringBuffer();
  var formNo = 0;

  void flushLine() {
    final t = buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.isNotEmpty) lines.add(t);
    buf.clear();
  }

  void close() {
    flushLine();
    if (title.isNotEmpty || lines.isNotEmpty || actions.isNotEmpty) {
      sections.add(BlockSection(title: title, lines: lines, warning: warning, actions: actions));
    }
    title = '';
    lines = <String>[];
    warning = null;
    actions = <BlockAction>[];
  }

  void walk(dom.Node n) {
    if (n is dom.Text) {
      buf.write(n.text);
      return;
    }
    if (n is! dom.Element) return;
    final tag = n.localName;
    if (tag == 'script' || tag == 'style') return;
    if ((tag == 'b' && n.classes.contains('font-l')) || tag == 'h1' || tag == 'h2' || tag == 'h3') {
      close();
      title = n.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      return;
    }
    if (tag == 'b' && n.classes.contains('p')) {
      flushLine();
      warning = n.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      return;
    }
    if (tag == 'form') {
      flushLine();
      actions.addAll(_formActions(n, formNo++));
      return;
    }
    if (tag == 'br' || tag == 'hr') {
      flushLine();
      return;
    }
    final block = tag == 'p' || tag == 'div' || tag == 'table' || tag == 'tr';
    if (block) flushLine();
    for (final c in n.nodes) {
      walk(c);
    }
    if (block) flushLine();
  }

  for (final c in root.nodes) {
    walk(c);
  }
  close();
  return sections;
}

List<BlockAction> _formActions(dom.Element form, int no) {
  final hidden = <String, String>{
    for (final i in form.querySelectorAll('input[type="hidden"]'))
      if ((i.attributes['name'] ?? '').isNotEmpty) i.attributes['name']!: i.attributes['value'] ?? '',
  };
  // поле для кода: любое видимое текстовое поле
  final codeInput = form.querySelectorAll('input').where((i) {
    final t = (i.attributes['type'] ?? 'text').toLowerCase();
    return (t == 'text' || t == 'tel' || t == 'number' || t == 'password') &&
        (i.attributes['name'] ?? '').isNotEmpty;
  }).firstOrNull;
  final code = codeInput?.attributes['name'];
  final codeLength = int.tryParse(codeInput?.attributes['maxlength'] ?? '');
  final buttons = [
    ...form.querySelectorAll('input[type="submit"]'),
    ...form.querySelectorAll('button'),
  ];
  // текст формы: биллинг пишет вопрос прямо в форме, рядом с кнопками
  // («для активации услуги нужно [кнопка] в смс»). кнопку заменяем её
  // названием в кавычках, поле кода выкидываем - оно рисуется отдельно
  final hintBuf = StringBuffer();
  void collect(dom.Node n) {
    if (n is dom.Text) {
      hintBuf.write(n.text);
    } else if (n is dom.Element) {
      final t = (n.attributes['type'] ?? '').toLowerCase();
      if (n.localName == 'input' && t == 'submit') {
        hintBuf.write(' «${(n.attributes['value'] ?? '').trim()}» ');
      } else if (n.localName == 'button') {
        hintBuf.write(' «${n.text.trim()}» ');
      } else if (n.localName == 'br') {
        hintBuf.write('\n');
      } else if (n.localName != 'input' && n.localName != 'script') {
        n.nodes.forEach(collect);
      }
    }
  }

  form.nodes.forEach(collect);
  // текст, где остались только названия кнопок, ничего не добавляет
  final hint = hintBuf
      .toString()
      .split('\n')
      .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((l) => l.isNotEmpty && l.replaceAll(RegExp(r'«[^»]*»'), '').trim().isNotEmpty)
      .join('\n')
      .replaceAll(RegExp(r'\s+:'), ':');
  return [
    for (final b in buttons)
      BlockAction(
        label: (b.attributes['value'] ?? b.text).replaceAll(RegExp(r'\s+'), ' ').trim(),
        fields: {
          ...hidden,
          if ((b.attributes['name'] ?? '').isNotEmpty) b.attributes['name']!: b.attributes['value'] ?? b.text.trim(),
        },
        codeField: code,
        codeLength: codeLength,
        hint: hint.isEmpty ? null : hint,
        form: no,
      ),
  ];
}

/// строки ответа, которых не было на странице до нажатия: то, что биллинг
/// сказал про результат («блокировка установлена», «код отправлен» и т.п.)
List<String> newBlockLines(List<BlockSection> before, List<BlockSection> after) {
  Iterable<String> all(BlockSection s) =>
      [if (s.title.isNotEmpty) s.title, ...s.lines, if (s.warning != null) s.warning!];
  final old = {for (final s in before) ...all(s)};
  return [
    for (final s in after)
      for (final l in all(s))
        if (!old.contains(l)) l,
  ];
}

/// биллинг отверг код: пишет «неверный код» в ответе или прямо в форме
bool blockCodeRejected(List<String> reply, List<BlockSection> after) => [
      ...reply,
      for (final s in after) ...[
        ...s.lines,
        if (s.warning != null) s.warning!,
        for (final a in s.actions)
          if (a.hint != null) a.hint!,
      ],
    ].any((l) => l.toLowerCase().contains('невер'));

/// «блокировка» в текстах биллинга -> «приостановка», с сохранением падежа и
/// заглавной буквы. «разблокировать» становится «снять приостановку»
String softBlockWording(String s) {
  const pairs = [
    ('разблокировать', 'снять приостановку'),
    ('разблокирован', 'возобновлен'),
    ('заблокировать', 'приостановить'),
    ('заблокирован', 'приостановлен'),
    ('блокировк', 'приостановк'),
    ('в блоке', 'на приостановке'),
  ];
  var out = s;
  for (final (from, to) in pairs) {
    out = out.replaceAllMapped(RegExp(from, caseSensitive: false), (m) {
      final word = m.group(0)!;
      return word[0] == word[0].toUpperCase() ? to[0].toUpperCase() + to.substring(1) : to;
    });
  }
  return out;
}

enum BlockKind { suspend, resume, cancel, other }

/// что делает кнопка биллинга: по ней красим кнопку и показываем статус
BlockKind blockActionKind(String label) {
  final l = label.toLowerCase().trim();
  if (l == 'нет' || l.startsWith('отмен')) return BlockKind.cancel;
  if (l.contains('разблокир') || l.contains('снять') ||
      (l.contains('включить') && !l.contains('отключить'))) {
    return BlockKind.resume;
  }
  if (l == 'да' || l.contains('отключить') || l.contains('заблокировать')) return BlockKind.suspend;
  return BlockKind.other;
}

/// одна строка человеческим языком вместо абзацев биллинга; null - раздел
/// незнакомый, тогда показываем текст биллинга как есть
String? blockSummary(String title) {
  final t = title.toLowerCase();
  if (t.contains('долгосроч')) {
    return 'На отпуск: дни тарифа не сгорают, срок сдвигается. '
        'Не чаще раза в три месяца, дольше двух месяцев - тариф отключится';
  }
  if (t.contains('краткосроч')) {
    return 'Отключить и включить интернет можно в любой момент, например на ночь для детей. '
        'Дни тарифа при этом идут';
  }
  return null;
}
