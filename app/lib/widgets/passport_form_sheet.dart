import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme.dart';
import '../services/auth_store.dart';
import '../services/cabinet_parser.dart';
import '../utils/formatters.dart';

/// шторка паспортных данных. поля, подписи и галочку согласия берём из формы
/// биллинга в разделе тарифов, отправляем её же - как кнопка на сайте
class PassportFormSheet extends StatefulWidget {
  /// форма уже загружена (экран тарифов), иначе шторка загрузит её сама
  final PassportForm? form;
  final VoidCallback? onSaved;

  const PassportFormSheet({super.key, this.form, this.onSaved});

  static Future<void> show(BuildContext context, {PassportForm? form, VoidCallback? onSaved}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.5),
      builder: (_) => PassportFormSheet(form: form, onSaved: onSaved),
    );
  }

  @override
  State<PassportFormSheet> createState() => _PassportFormSheetState();
}

class _PassportFormSheetState extends State<PassportFormSheet> {
  final _formKey = GlobalKey<FormState>();
  final _controllers = <String, TextEditingController>{};
  PassportForm? _form;
  bool _loading = false;
  bool _agreed = false;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _form = widget.form;
    if (_form == null) _load();
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    PassportForm? f;
    try {
      final token = await AuthStore().appToken;
      if (token != null) f = await CabinetParser.fetchPassportForm(token);
    } catch (e) {
      debugPrint('форма паспорта: $e');
    }
    if (!mounted) return;
    setState(() {
      _form = f;
      _loading = false;
    });
  }

  TextEditingController _c(String name) => _controllers.putIfAbsent(name, TextEditingController.new);

  Future<void> _openOnWeb() async {
    try {
      final token = await AuthStore().appToken;
      final url = token == null ? null : await CabinetParser.getTariffsWebUrl(token);
      if (url != null) await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('кабинет на сайте: $e');
    }
  }

  Future<void> _submit() async {
    final form = _form!;
    if (!_formKey.currentState!.validate()) return;
    if (form.agree && !_agreed) {
      setState(() => _error = 'Отметьте согласие внизу формы');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    String? error;
    try {
      final token = await AuthStore().appToken;
      if (token == null) throw Exception('auth_expired');
      error = await CabinetParser.submitPassportForm(token, form, {
        for (final f in form.inputs) f.name: _c(f.name).text.trim(),
      });
    } catch (e) {
      debugPrint('отправка паспорта: $e');
      error = 'Не получилось отправить, попробуйте ещё раз';
    }
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    if (error == null) {
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      widget.onSaved?.call();
      messenger.showSnackBar(const SnackBar(content: Text('Паспортные данные сохранены, теперь можно выбрать тариф')));
      return;
    }
    setState(() {
      _submitting = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    return Container(
      decoration: BoxDecoration(
        color: p.bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: p.line)),
      ),
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(color: p.line, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 16),
              Text('Паспортные данные', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: p.ink)),
              const SizedBox(height: 4),
              Text('Без них биллинг не даёт выбрать тариф и приостановить интернет - этого требует закон «О связи»',
                  style: TextStyle(fontSize: 13.5, color: p.inkMute, height: 1.35)),
              const SizedBox(height: 16),
              ..._content(),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _content() {
    final p = context.p;
    if (_loading) {
      return const [SizedBox(height: 120, child: Center(child: CircularProgressIndicator(color: AppColors.brand)))];
    }
    final form = _form;
    if (form == null) {
      return [
        Text('Биллинг сейчас не показывает форму паспорта. Если тариф всё равно не выбирается, заполните данные на сайте',
            style: TextStyle(fontSize: 14, color: p.ink, height: 1.35)),
        const SizedBox(height: 16),
        SizedBox(height: 48, child: FilledButton(onPressed: _load, child: const Text('Повторить'))),
        const SizedBox(height: 8),
        SizedBox(height: 48, child: TextButton(onPressed: _openOnWeb, child: const Text('Открыть на сайте'))),
      ];
    }
    return [
      if (form.notes.isNotEmpty) ...[
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.accent.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.accent.withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final n in form.notes)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(n, style: TextStyle(fontSize: 13, color: p.ink, height: 1.35)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],
      Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final f in form.inputs) ...[
              if (f.label.isNotEmpty) ...[
                Text(_cap(f.label), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.ink)),
                const SizedBox(height: 6),
              ],
              _field(f),
              const SizedBox(height: 14),
            ],
          ],
        ),
      ),
      if (form.agree)
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _agreed = !_agreed),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                Checkbox(
                  value: _agreed,
                  activeColor: AppColors.brand,
                  onChanged: (v) => setState(() => _agreed = v ?? false),
                ),
                Expanded(
                  child: Text(form.agreeLabel.isEmpty ? 'Согласен' : _cap(form.agreeLabel),
                      style: TextStyle(fontSize: 13.5, color: p.ink, height: 1.3)),
                ),
              ],
            ),
          ),
        ),
      if (_error != null) ...[
        const SizedBox(height: 8),
        Text(_error!, style: const TextStyle(fontSize: 13, color: AppColors.danger, fontWeight: FontWeight.w600)),
      ],
      const SizedBox(height: 16),
      SizedBox(
        height: 52,
        child: FilledButton(
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Записать данные'),
        ),
      ),
      const SizedBox(height: 8),
      SizedBox(
        height: 48,
        child: TextButton(onPressed: _submitting ? null : _openOnWeb, child: const Text('Заполнить на сайте')),
      ),
    ];
  }

  Widget _field(PassportField f) {
    final p = context.p;
    final (hint, keyboard, formatters, check) = switch (f.kind) {
      PassportFieldKind.number => (
          '1234-567890',
          TextInputType.number,
          <TextInputFormatter>[PassportInputFormatter()],
          (String v) => v.replaceAll(RegExp(r'\D'), '').length == 10 ? null : 'Нужно 10 цифр: серия и номер',
        ),
      PassportFieldKind.date => (
          'ДД.ММ.ГГГГ',
          TextInputType.datetime,
          <TextInputFormatter>[DateInputFormatter()],
          (String v) => v.replaceAll(RegExp(r'\D'), '').length == 8 ? null : 'Дата целиком: ДД.ММ.ГГГГ',
        ),
      PassportFieldKind.text => (
          null,
          TextInputType.text,
          <TextInputFormatter>[],
          (String v) => v.trim().length >= 3 ? null : 'Заполните поле',
        ),
    };
    return TextFormField(
      controller: _c(f.name),
      keyboardType: keyboard,
      inputFormatters: formatters,
      textInputAction: TextInputAction.next,
      textCapitalization: f.kind == PassportFieldKind.text ? TextCapitalization.sentences : TextCapitalization.none,
      decoration: InputDecoration(
        hintText: hint,
        filled: true,
        fillColor: p.card,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
      validator: (v) => check(v ?? ''),
    );
  }

  static String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

/// экран раздела, который биллинг закрыл до ввода паспорта: тарифы, приостановка
class PassportRequired extends StatelessWidget {
  final PassportForm form;

  /// что без паспорта нельзя: «выбрать тариф», «приостановить интернет»
  final String action;
  final VoidCallback onSaved;

  const PassportRequired({super.key, required this.form, required this.action, required this.onSaved});

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(color: AppColors.brand.withValues(alpha: 0.12), shape: BoxShape.circle),
              child: const Icon(Icons.assignment_ind_outlined, color: AppColors.brand, size: 26),
            ),
            const SizedBox(height: 16),
            Text('Нужны паспортные данные',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: p.ink)),
            const SizedBox(height: 8),
            Text('Без них биллинг не даёт $action - этого требует закон «О связи». Данные уходят только в биллинг Интерры',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: p.inkMute, height: 1.4)),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                onPressed: () => PassportFormSheet.show(context, form: form, onSaved: onSaved),
                child: const Text('Ввести паспортные данные'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
