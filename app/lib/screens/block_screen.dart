import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../services/auth_store.dart';
import '../services/cabinet_parser.dart';
import '../services/demo_mode.dart';
import '../services/parental_code.dart';
import '../theme.dart';
import '../widgets/app_sheets.dart';
import '../widgets/motion_kit.dart';
import '../widgets/passport_form_sheet.dart';

/// блокировка интернета со страницы aaaprcn: долгосрочная (отпуск) и
/// краткосрочная (родительский контроль по коду из sms). страницу показываем
/// как её отдаёт биллинг - разделы, текст и кнопки, поэтому состояния, которых
/// мы ещё не видели (снять блок, ввести код), тоже появятся сами
class BlockScreen extends StatefulWidget {
  const BlockScreen({super.key});

  @override
  State<BlockScreen> createState() => _BlockScreenState();
}

class _BlockScreenState extends State<BlockScreen> {
  bool _loading = true;
  List<BlockSection> _sections = const [];

  /// без паспорта биллинг вместо блокировки показывает форму для него
  PassportForm? _passport;

  /// что биллинг ответил на последнюю кнопку
  List<String> _reply = const [];
  String? _busy;

  /// разделы, у которых раскрыт полный текст биллинга
  final Set<String> _open = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    String? html;
    if (DemoMode.isEnabled.value) {
      html = _demoPage;
    } else {
      try {
        final token = await AuthStore().appToken;
        if (token != null) html = await CabinetParser.fetchBlockPage(token);
      } catch (e) {
        debugPrint('блокировка не загрузилась: $e');
      }
    }
    if (!mounted) return;
    setState(() {
      _passport = html == null ? null : parsePassportForm(html, script: 'aaaprcn', oper: 'prcn');
      _sections = html == null || _passport != null ? const [] : parseBlockPage(html);
      _loading = false;
    });
    await _fillSavedCode();
  }

  /// код, сохранённый после прошлого принятого ввода
  String? _savedCode;

  /// подставляет сохранённый код, если биллинг просит код, а поле пустое
  Future<void> _fillSavedCode() async {
    final account = CabinetParser.currentAccount;
    if (DemoMode.isEnabled.value || account == null) return;
    if (!_sections.any((s) => s.actions.any((a) => a.needsCode))) return;
    final saved = await ParentalCode.read(account);
    if (!mounted || saved == null) return;
    setState(() {
      _savedCode = saved;
      if (_code.text.isEmpty) _code.text = saved;
    });
  }

  String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  /// текст биллинга как есть, только «блокировка» -> «приостановка»:
  /// так раздел называется в приложении, а «блокировка» звучит как наказание
  String _soft(String s) => softBlockWording(s);

  /// код, введённый последним: биллинг может спросить его ещё раз в следующей форме
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _press(BlockSection section, BlockAction action) async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (DemoMode.isEnabled.value) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('В демо-режиме приостановка недоступна')));
      return;
    }
    final code = _code.text.trim();
    if (action.needsCode && code.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Введите код из sms')));
      return;
    }
    // своё подтверждение - только перед долгосрочной и запросом sms.
    // «Отключить интернет» биллинг сам переспрашивает «Да/Нет», второй
    // вопрос подряд абоненты называли лишним
    final label = action.label.toLowerCase();
    final long = label.contains('заблокировать');
    final sms = label.contains('код') && !action.needsCode;
    if (long || sms) {
      final ok = await showConfirmSheet(
        context,
        icon: sms ? Icons.sms_outlined : Icons.lock_outline_rounded,
        title: _soft(_cap(action.label)),
        message: long
            ? 'Интернет отключится, пока приостановка не снята. Пользоваться ей можно не чаще раза в три месяца, '
                'а если она продлится больше двух месяцев, тариф отключится'
            : 'Биллинг пришлёт sms с кодом на номер из кабинета',
        confirmLabel: _soft(_cap(action.label)),
        danger: long,
      );
      if (!ok || !mounted) return;
    }
    await _submit(action, action.needsCode ? code : null);
  }

  Future<void> _submit(BlockAction action, String? code) async {
    setState(() => _busy = action.label);
    String? html;
    try {
      final token = await AuthStore().appToken;
      if (token != null) html = await CabinetParser.submitBlockAction(token, action, code: code);
    } catch (e) {
      debugPrint('кнопка блокировки: $e');
    }
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    final before = _sections;
    final after = html == null ? const <BlockSection>[] : parseBlockPage(html);
    setState(() {
      _busy = null;
      _reply = html == null
          ? const ['Биллинг не ответил. Проверьте интернет и попробуйте ещё раз']
          : newBlockLines(before, after);
      // ответ - это та же страница в новом состоянии; если в нём нет кнопок,
      // перечитываем раздел
      if (after.any((s) => s.actions.isNotEmpty)) _sections = after;
    });
    if (code != null && html != null) await _rememberCode(code, after);
    if (after.every((s) => s.actions.isEmpty)) await _load();
  }

  /// принятый код запоминаем, отвергнутый забываем, чтобы не подставлять его снова
  Future<void> _rememberCode(String code, List<BlockSection> after) async {
    final account = CabinetParser.currentAccount;
    if (account == null) return;
    if (blockCodeRejected(_reply, after)) {
      await ParentalCode.forget(account);
      _savedCode = null;
    } else {
      await ParentalCode.save(account, code);
      _savedCode = code;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Приостановка интернета')),
      body: _body(),
    );
  }

  Widget _body() {
    final p = context.p;
    if (_loading) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: const [
          SkeletonBox(width: double.infinity, height: 200, radius: 20),
          SizedBox(height: 12),
          SkeletonBox(width: double.infinity, height: 160, radius: 20),
        ],
      );
    }
    final passport = _passport;
    if (passport != null) return PassportRequired(form: passport, action: 'приостановить интернет', onSaved: _load);
    if (_sections.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Не удалось открыть приостановку',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.ink)),
              const SizedBox(height: 16),
              FilledButton(onPressed: _load, child: const Text('Повторить')),
            ],
          ),
        ),
      );
    }
    return RefreshIndicator(
      color: AppColors.brand,
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          if (_reply.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                color: AppColors.brand.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.brand.withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final l in _reply)
                    Text(_soft(_cap(l)), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.ink, height: 1.35)),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (_stateLine() case final st?) ...[
            // обычной строкой, без значка-пилюли: статус тут один и не меняется на глазах
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
              child: Text.rich(
                TextSpan(children: [
                  const TextSpan(text: 'Сейчас интернет '),
                  TextSpan(
                    text: st ? 'приостановлен' : 'включён',
                    style: TextStyle(fontWeight: FontWeight.w700, color: context.p.ink),
                  ),
                ]),
                style: TextStyle(fontSize: 15, color: context.p.inkMute),
              ),
            ),
          ],
          for (final s in _sections) ...[
            _section(s),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }

  Widget _section(BlockSection s) {
    final p = context.p;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: cardBox(context, radius: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (s.title.isNotEmpty)
            Text(_soft(s.title), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: p.ink)),
          if (blockSummary(s.title) case final sum?) ...[
            const SizedBox(height: 6),
            Text(sum, style: TextStyle(fontSize: 14, color: p.ink, height: 1.4)),
            if (s.lines.isNotEmpty || s.warning != null) ...[
              if (_open.contains(s.title)) ..._billingText(s),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    padding: EdgeInsets.zero,
                    foregroundColor: p.inkMute,
                  ),
                  onPressed: () => setState(() =>
                      _open.contains(s.title) ? _open.remove(s.title) : _open.add(s.title)),
                  child: Text(_open.contains(s.title) ? 'Скрыть' : 'Подробнее'),
                ),
              ),
            ],
          ] else
            ..._billingText(s),
          for (final group in _forms(s.actions)) ...[
            if (group.first.hint != null) ...[
              const SizedBox(height: 12),
              // биллинг пишет ошибку кода в той же форме: её выделяем
              for (final line in group.first.hint!.split('\n'))
                Text(_soft(_cap(line)),
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: line.toLowerCase().contains('невер') ? AppColors.danger : p.ink,
                        height: 1.35)),
            ],
            if (group.first.needsCode) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _code,
                maxLength: group.first.codeLength,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                decoration: InputDecoration(
                  hintText: group.first.codeLength != null
                      ? '${group.first.codeLength} цифр из sms родительского контроля'
                      : 'Код из sms',
                  counterText: '',
                  helperText: _savedCode != null && _code.text == _savedCode
                      ? 'Код подставлен из прошлого раза'
                      : null,
                ),
                onChanged: (_) => setState(() {}),
                onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
              ),
            ],
            for (final a in group) ...[
              const SizedBox(height: 12),
              SizedBox(
                height: 48,
                child: _busy == a.label
                    ? const Center(child: CircularProgressIndicator(color: AppColors.brand))
                    : _button(s, a),
              ),
            ],
          ],
          if (_codeLocked(s.actions)) ...[
            const SizedBox(height: 14),
            Text(
              'Код приходит одной sms и дальше не меняется, повторно биллинг его не присылает. '
              'После первого ввода приложение его запомнит. Если sms потерялась, код сбросят в поддержке',
              style: TextStyle(fontSize: 13, color: p.inkMute, height: 1.4),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 48,
              child: TextButton.icon(
                onPressed: () => launchUrl(Uri(scheme: 'tel', path: AppConfig.supportPhone),
                    mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.phone_in_talk_rounded, size: 18),
                label: const Text('Позвонить: ${AppConfig.supportPhoneHuman}'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

extension on _BlockScreenState {
  /// приостановлен ли интернет сейчас - по кнопкам, которые показал биллинг.
  /// null - по странице не понять (например, открыт вопрос «да/нет»)
  bool? _stateLine() {
    final kinds = [for (final s in _sections) for (final a in s.actions) blockActionKind(a.label)];
    if (kinds.contains(BlockKind.resume)) return true;
    if (kinds.contains(BlockKind.suspend)) return false;
    return null;
  }

  List<Widget> _billingText(BlockSection s) {
    final p = context.p;
    return [
      for (final l in s.lines) ...[
        const SizedBox(height: 6),
        Text(_soft(l), style: TextStyle(fontSize: 13.5, color: p.inkMute, height: 1.4)),
      ],
      if (s.warning != null) ...[
        const SizedBox(height: 6),
        Text(_soft(s.warning!),
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.ink, height: 1.4)),
      ],
    ];
  }

  /// отключение - красное, включение - фирменное, «нет» - просто текстом
  Widget _button(BlockSection s, BlockAction a) {
    final label = Text(_soft(_cap(a.label)), textAlign: TextAlign.center);
    final onPressed = _busy != null ? null : () => _press(s, a);
    return switch (blockActionKind(a.label)) {
      BlockKind.suspend => FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
          onPressed: onPressed,
          child: label,
        ),
      BlockKind.resume => FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.brand, foregroundColor: Colors.white),
          onPressed: onPressed,
          child: label,
        ),
      BlockKind.cancel => TextButton(onPressed: onPressed, child: label),
      BlockKind.other => OutlinedButton(onPressed: onPressed, child: label),
    };
  }
}

/// после первой sms биллинг держит форму кода и убирает кнопку «получить код»,
/// а повторный запрос молча игнорирует (проверено дампом). потерянный код
/// сбрасывает только поддержка
bool _codeLocked(List<BlockAction> actions) =>
    actions.any((a) => a.needsCode) && !actions.any((a) => a.fields.containsKey('isms'));

/// кнопки по формам, в порядке страницы
List<List<BlockAction>> _forms(List<BlockAction> actions) {
  final out = <List<BlockAction>>[];
  for (final a in actions) {
    if (out.isNotEmpty && out.last.first.form == a.form) {
      out.last.add(a);
    } else {
      out.add([a]);
    }
  }
  return out;
}

// страница из дампа для демо-режима и скриншотов
const _demoPage = """
<td id="aaatds"><b class="font-l">Долгосрочная блокировка</b><br>
<p>Данная блокировка предназначена для особых редких случаев, таких, например, как отпуск.<br> Ей можно пользоваться не чаще, чем раз в три месяца.<br> Время окончания тарифа в данном случае пересчитывается (к нему добавляются дни, проведённые в блоке).<br> Действующий тариф будет автоматически отключен, если продолжительность блокировки составит более двух месяцев.</p><br><form method="post" action=""><input type="hidden" name="sets" value="down"><input class="btn" type="submit" name="btn" value="заблокировать учётную запись"></form><br><br><h2>Краткосрочная блокировка</h2>Данной блокировкой можно пользоваться сколь угодно часто.<br> Её можно использовать, например, для родительского контроля.<br><b class="p">Время окончания тарифа при таком типе блокировки не пересчитывается.</b><br><form action="" method="post">для активации услуги нужно <input class="btn" type="submit" name="isms" value="получить код родительского контроля"> в смс</form></td>""";
