import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme.dart';
import '../services/auth_store.dart';
import '../services/balance_store.dart';
import '../services/cabinet_parser.dart';
import '../services/charge_reminder.dart';
import '../services/analytics.dart';
import '../services/debug_dump.dart';
import '../services/quick_actions_service.dart';
import '../services/demo_mode.dart';
import '../widgets/design_system.dart';
import '../widgets/app_sheets.dart';
import '../widgets/motion_kit.dart';
import '../widgets/cabinet_skeleton.dart';
import '../utils/billing_math.dart';
import 'home_tab.dart';
import 'diagnostics_screen.dart';
import 'register_screen.dart';
import 'settings_screen.dart';
import 'payments_history_screen.dart';
import 'services_screen.dart';
import 'premium_tv_screen.dart';
import '../widgets/payment_modal.dart';
import '../widgets/passport_form_sheet.dart';

class CabinetScreen extends StatefulWidget {
  const CabinetScreen({super.key});

  @override
  State<CabinetScreen> createState() => _CabinetScreenState();
}

class _CabinetScreenState extends State<CabinetScreen> with WidgetsBindingObserver {
  bool _loading = true;
  String? _error;
  CabinetData? _data;
  
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    QuickActionsService.homeRequested.addListener(_refreshFromEvent);
    QuickActionsService.paymentRequested.addListener(_openPayment);
    DemoMode.isEnabled.addListener(_onDemoChanged);
    BalanceStore.restore();
    _refresh();
  }
  
  void _onDemoChanged() {
    if (mounted) _refresh();
  }

  void _refreshFromEvent() {
    setState(() => _currentIndex = 0);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    QuickActionsService.homeRequested.removeListener(_refreshFromEvent);
    QuickActionsService.paymentRequested.removeListener(_openPayment);
    DemoMode.isEnabled.removeListener(_onDemoChanged);
    _payAccounts.dispose();
    _payLoading.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh(silent: true);
    }
  }

  /// идёт обновление при уже показанных данных - по карточке баланса бежит блик
  bool _refreshing = false;

  Future<void> _refresh({bool silent = false}) async {
    if (_data != null && mounted) setState(() => _refreshing = true);
    try {
      await _load(silent: silent);
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    if (DemoMode.isEnabled.value) {
      final demo = DemoMode.demoCabinetData;
      await BalanceStore.update(demo.balance, account: demo.account);
      if (mounted) {
        setState(() {
          _data = demo;
          _loading = false;
          _error = null;
        });
      }
      return;
    }

    final token = await AuthStore().appToken;
    if (token == null) {
      _resetToRegister();
      return;
    }

    try {
      final saved = await AuthStore().selectedAccount;
      // обновление не должно сбрасывать выбранный договор на первый
      final selected = _data != null ? CabinetParser.activeLogin : null;
      CabinetData? data;
      if (selected != null) {
        try {
          data = await CabinetParser.fetchCabinetData(token, targetUrl: selected);
        } catch (e) {
          if (e.toString().contains('auth_expired')) rethrow;
          data = null; // ссылка договора протухла - грузим по умолчанию
        }
        if (data != null) {
          final prev = _data!;
          data = data.copyWith(
            fullName: !CabinetParser.isPlaceholderName(data.fullName)
                ? data.fullName
                : prev.fullName,
            address: data.address.isNotEmpty ? data.address : prev.address,
            accounts: prev.accounts, // на странице договора списка выбора нет
          );
        }
      }
      data ??= await CabinetParser.fetchCabinetData(token, preferKey: saved);
      if (data == null) throw Exception('data is null');

      await BalanceStore.update(data.balance, account: data.account);
      ChargeReminder.update(data);
      Analytics.cabinetOpened();

      if (mounted) {
        setState(() {
          _data = data;
          _loading = false;
        });
        // несколько счетов и выбора ещё не было (первый вход) - спрашиваем сразу
        if (data.accounts.length > 1 && CabinetParser.pickAccount(data.accounts, saved) == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _askAccount());
        }
      }
    } catch (e) {
      if (e.toString().contains('auth_expired')) {
        await AuthStore().clear();
        _resetToRegister();
        return;
      }
      if (mounted) {
        setState(() {
          if (!silent) _error = 'Не удалось загрузить данные. Проверьте интернет.';
          _loading = false;
        });
      }
    }
  }

  void _resetToRegister() {
    if (DemoMode.isEnabled.value) return;
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const RegisterScreen()),
      (route) => false,
    );
  }

  Future<void> _openPayment() async {
    final d = _data;
    final account = d?.account ?? '';
    // биллинг не рекомендовал сумму - подставляем, сколько не хватает на списание
    final lack = d == null || d.recommendedPayment != null
        ? null
        : lackBeforeCharge(d.balance, d.nextCharge, d.nextPaymentDate, DateTime.now());
    await PaymentModal.show(
      context,
      account: account,
      recommendedAmount: lack != null ? '${lack.ceil()} ₽' : d?.recommendedPayment,
      recommendedLabel: lack != null
          ? 'Не хватает на ближайшее списание'
          : 'Рекомендуемая сумма для включения услуг',
    );
  }

  void _openPassportForm() {
    PassportFormSheet.show(context, onSaved: () => _refresh());
  }

  /// loginUrl договора -> номер лицевого счёта и адрес, подгружаются при открытии окна выбора
  final ValueNotifier<Map<String, ({String number, String address})>> _payAccounts =
      ValueNotifier({});

  final ValueNotifier<bool> _payLoading = ValueNotifier(false);

  Future<void> _loadPayAccounts() async {
    if (DemoMode.isEnabled.value) return;
    final token = await AuthStore().appToken;
    if (token == null) return;
    final jobs = <Future<void>>[];
    for (final acc in _data?.accounts ?? const <AccountOption>[]) {
      if (_payAccounts.value.containsKey(acc.loginUrl)) continue;
      jobs.add(CabinetParser.fetchPayAccount(token, acc.loginUrl).then((info) {
        if (!mounted || (info.number.isEmpty && info.address.isEmpty)) return;
        _payAccounts.value = {..._payAccounts.value, acc.loginUrl: info};
      }));
    }
    if (jobs.isEmpty) return;
    _payLoading.value = true;
    await Future.wait(jobs);
    if (mounted) _payLoading.value = false;
  }

  /// долгое нажатие на чип договора: сырые страницы кабинета для разбора
  /// вёрстки. шлём на компьютер разработчика в той же wi-fi сети
  /// (app/tool/dump_server.dart), а если адрес пустой или комп не ответил - в буфер
  Future<void> _copyDebugPages() async {
    final token = await AuthStore().appToken;
    if (token == null || !mounted) return;
    HapticFeedback.mediumImpact();
    final saved = await DebugDump.savedTarget() ?? '';
    if (!mounted) return;
    final target = await showAppSheet<String>(context, _DumpTargetSheet(initial: saved));
    if (target == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(const SnackBar(
      content: Text('Собираю страницы кабинета...'),
      duration: Duration(seconds: 2),
    ));
    final dump = await CabinetParser.collectDebugDump(token);
    final kb = (dump.length / 1024).round();
    if (target.isNotEmpty && await DebugDump.send(target, dump)) {
      messenger.showSnackBar(SnackBar(
        content: Text('Дамп отправлен на компьютер, $kb КБ'),
        duration: const Duration(seconds: 4),
      ));
      return;
    }
    await Clipboard.setData(ClipboardData(text: dump));
    messenger.showSnackBar(SnackBar(
      content: Text(target.isEmpty
          ? 'Скопировано $kb КБ, вставьте в чат'
          : 'Компьютер не ответил. Скопировано $kb КБ, вставьте в чат'),
      duration: const Duration(seconds: 5),
    ));
  }

  bool _asking = false;

  /// выбор счёта при первом входе. закрыли шторку, не выбрав, - остаётся
  /// открытый счёт, и больше не спрашиваем
  Future<void> _askAccount() async {
    if (_asking || !mounted || _data == null) return;
    _asking = true;
    await _showAccountPicker(
        hint: 'К номеру привязано несколько лицевых счетов. Выберите, какой открыть, '
            'сменить его можно на главной');
    _asking = false;
    final accounts = _data?.accounts ?? const <AccountOption>[];
    if (!mounted || accounts.length < 2) return;
    if (CabinetParser.pickAccount(accounts, await AuthStore().selectedAccount) != null) return;
    // activeLogin биллинг мог заменить свежей ссылкой - тогда узнаём по фио
    final current = accounts.where((a) => a.loginUrl == CabinetParser.activeLogin).firstOrNull ??
        accounts.where((a) => a.name == _data?.fullName).singleOrNull;
    if (current != null) {
      await AuthStore().saveSelectedAccount(CabinetParser.accountKeyOf(accounts, current));
    }
  }

  Future<void> _showAccountPicker({String? hint}) async {
    if (_data == null || _data!.accounts.isEmpty) return;
    _loadPayAccounts();
    await showAppSheet(
      context,
      _AccountPickerBody(
        hint: hint,
        accounts: _data!.accounts,
        payAccounts: _payAccounts,
        payLoading: _payLoading,
        isCurrent: (acc, number) =>
            (number.isNotEmpty && number == _data!.account) ||
            (number.isEmpty && _data!.fullName == acc.name),
        onSelect: _selectAccount,
      ),
    );
  }

  /// растёт при смене договора: по нему вкладки услуг, ТВ и истории
  /// пересоздаются и грузят данные нового договора, а не первого
  int _selectionEpoch = 0;

  Future<void> _selectAccount(AccountOption acc) async {
    if (DemoMode.isEnabled.value) {
      final demoBalance = acc.accountId == '654321' ? -150.00 : 1250.00;
      BalanceStore.update(demoBalance, account: acc.accountId);
      setState(() {
        _selectionEpoch++;
        _data = CabinetData(
          balance: acc.accountId == '654321' ? -150.00 : 1250.00,
          account: acc.accountId,
          fullName: acc.name,
          tariff: 'Месяц 100М',
          address: acc.address,
          login: acc.accountId,
          isRestricted: acc.accountId == '654321',
          recommendedPayment: acc.accountId == '654321' ? '1 350 ₽' : null,
          accounts: _data!.accounts,
          rawHtml: '',
        );
      });
      return;
    }

    setState(() => _loading = true);
    try {
      final token = await AuthStore().appToken;
      if (token == null) return;
      final newData = await CabinetParser.fetchCabinetData(token, targetUrl: acc.loginUrl);
      if (mounted && newData != null) {
        await AuthStore().saveSelectedAccount(CabinetParser.accountKeyOf(_data!.accounts, acc));
        if (!mounted) return;
        final account = newData.account.isNotEmpty
            ? newData.account
            : (_payAccounts.value[acc.loginUrl]?.number ?? '');
        await BalanceStore.update(newData.balance, account: account);
        if (!mounted) return;
        setState(() {
          _selectionEpoch++;
          _data = newData.copyWith(
            account: account,
            fullName: !CabinetParser.isPlaceholderName(newData.fullName)
                ? newData.fullName
                : acc.name,
            address: newData.address.isNotEmpty
                ? newData.address
                : (acc.address.isNotEmpty
                    ? acc.address
                    : (_payAccounts.value[acc.loginUrl]?.address ?? '')),
            accounts: _data!.accounts,
          );
          ChargeReminder.update(_data!);
          _loading = false;
        });
      }
    } catch (e) {
      debugPrint('Switch account error: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  String get _appBarTitle {
    switch (_currentIndex) {
      case 0:
        final name = _data == null ? null : firstName(_data!.fullName);
        final hello = greeting(DateTime.now());
        return name == null ? hello : '$hello, $name';
      case 1: return 'Услуги и тарифы';
      case 2: return 'Телевидение';
      case 3: return 'История операций';
      default: return 'Личный кабинет';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_appBarTitle),
        actions: [
          if (_currentIndex != 0) _balanceChip(),
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Настройки',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const SettingsScreen(),
                settings: const RouteSettings(name: 'settings'),
              ),
            ),
          ),
        ],
      ),
      body: IndexedStack(
        index: _currentIndex,
        children: [
          _buildHomeTab(),
          ServicesScreen(
            key: ValueKey('services$_selectionEpoch'),
            needsPassport: _data?.needsPassportData ?? false,
            onOpenPassportForm: _openPassportForm,
          ),
          PremiumTvScreen(key: ValueKey('tv$_selectionEpoch')),
          PaymentsHistoryScreen(key: ValueKey('history$_selectionEpoch')),
        ],
      ),
      bottomNavigationBar: _buildBottomNav(),
    );
  }

  Widget _buildHomeTab() {
    if (_loading && _data == null) {
      return const CabinetSkeleton();
    }
    if (_error != null && _data == null) {
      return _errorOverlay();
    }
    if (_data == null) return const SizedBox.shrink();
    return HomeTab(
      data: _data!,
      refreshing: _refreshing,
      onRefresh: () => _refresh(silent: true),
      onPay: _openPayment,
      onPickAccount: _showAccountPicker,
      onDumpPages: DemoMode.isEnabled.value || !DebugDump.enabled ? null : _copyDebugPages,
      onOpenPassport: _openPassportForm,
      onOpenTab: (i) => setState(() => _currentIndex = i),
    );
  }

  Widget _buildBottomNav() {
    return ModernBottomNav(
      currentIndex: _currentIndex,
      onTap: (index) => setState(() => _currentIndex = index),
      items: const [
        ModernNavItem(
          activeIcon: Icons.home_rounded,
          inactiveIcon: Icons.home_outlined,
          label: 'Главная',
        ),
        ModernNavItem(
          activeIcon: Icons.grid_view_rounded,
          inactiveIcon: Icons.grid_view_outlined,
          label: 'Услуги',
        ),
        ModernNavItem(
          activeIcon: Icons.tv_rounded,
          inactiveIcon: Icons.tv_outlined,
          label: 'ТВ',
        ),
        ModernNavItem(
          activeIcon: Icons.receipt_long_rounded,
          inactiveIcon: Icons.receipt_long_outlined,
          label: 'История',
        ),
      ],
    );
  }

  Widget _balanceChip() => ValueListenableBuilder<BalanceInfo?>(
        valueListenable: BalanceStore.notifier,
        builder: (context, info, _) {
          if (info == null) return const SizedBox.shrink();
          final negative = info.amount < 0;
          final dark = Theme.of(context).brightness == Brightness.dark;
          final color = negative
              ? AppColors.danger
              : (dark ? AppColors.brand : AppColors.brandInk);
          return Center(
            child: GestureDetector(
              onTap: _openPayment,
              child: Container(
                margin: const EdgeInsets.only(right: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.account_balance_wallet_rounded, size: 15, color: color),
                    const SizedBox(width: 6),
                    Text(
                      BalanceStore.format(info.amount),
                      style: TextStyle(
                        color: color,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );

  Widget _errorOverlay() => Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.wifi_off_rounded, color: AppColors.brand, size: 48),
            const SizedBox(height: 16),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.p.ink, fontSize: 15, height: 1.4, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () => _refresh(),
              icon: const Icon(Icons.refresh, size: 20),
              label: const Text('Повторить'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const DiagnosticsScreen(),
              )),
              child: const Text('Диагностика сети'),
            ),
          ],
        ),
      );
}


/// содержимое шторки выбора счёта: фио, под ним адрес, ниже номер счёта
class _AccountPickerBody extends StatefulWidget {
  /// пояснение под заголовком - при первом входе
  final String? hint;
  final List<AccountOption> accounts;
  final ValueNotifier<Map<String, ({String number, String address})>> payAccounts;
  final ValueNotifier<bool> payLoading;
  final bool Function(AccountOption acc, String number) isCurrent;
  final Future<void> Function(AccountOption acc) onSelect;

  const _AccountPickerBody({
    this.hint,
    required this.accounts,
    required this.payAccounts,
    required this.payLoading,
    required this.isCurrent,
    required this.onSelect,
  });

  @override
  State<_AccountPickerBody> createState() => _AccountPickerBodyState();
}

class _AccountPickerBodyState extends State<_AccountPickerBody> {
  String? _busy;

  Future<void> _tap(AccountOption acc) async {
    if (_busy != null) return;
    HapticFeedback.selectionClick();
    setState(() => _busy = acc.loginUrl);
    await widget.onSelect(acc);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Лицевые счета',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: context.p.ink,
          ),
        ),
        if (widget.hint != null) ...[
          const SizedBox(height: 6),
          Text(widget.hint!,
              style: TextStyle(fontSize: 13.5, height: 1.35, color: context.p.inkMute)),
        ],
        const SizedBox(height: 14),
        Flexible(
          child: SingleChildScrollView(
            child: ValueListenableBuilder<Map<String, ({String number, String address})>>(
              valueListenable: widget.payAccounts,
              builder: (_, payAccounts, __) => ValueListenableBuilder<bool>(
                valueListenable: widget.payLoading,
                builder: (_, loading, __) => Column(
                  children: [
                    for (final acc in widget.accounts) ...[
                      Builder(builder: (_) {
                        final info = payAccounts[acc.loginUrl];
                        final number = info?.number ??
                            (DemoMode.isEnabled.value ? acc.accountId : '');
                        final address = acc.address.isNotEmpty
                            ? prettyAddress(acc.address)
                            : prettyAddress(info?.address ?? '');
                        return _AccountRow(
                          account: acc,
                          number: number,
                          address: address,
                          numberLoading: loading && info == null,
                          current: widget.isCurrent(acc, number),
                          busy: _busy == acc.loginUrl,
                          onTap: () => _tap(acc),
                        );
                      }),
                      const SizedBox(height: 8),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AccountRow extends StatelessWidget {
  final AccountOption account;
  final String number;
  final String address;
  final bool numberLoading;
  final bool current;
  final bool busy;
  final VoidCallback onTap;

  const _AccountRow({
    required this.account,
    required this.number,
    required this.address,
    required this.numberLoading,
    required this.current,
    required this.busy,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    return Pressable(
      onTap: current ? null : onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: current ? AppColors.brand.withValues(alpha: 0.08) : p.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: current ? AppColors.brand : p.line,
            width: current ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    account.name,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: current ? FontWeight.w800 : FontWeight.w700,
                      color: p.ink,
                    ),
                  ),
                  if (address.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      address,
                      style: TextStyle(fontSize: 13.5, color: p.inkMute, height: 1.25),
                    ),
                  ],
                  const SizedBox(height: 3),
                  if (number.isNotEmpty)
                    Text(
                      'Лицевой счёт $number',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: p.inkFaint,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    )
                  else if (numberLoading)
                    Container(
                      width: 120,
                      height: 11,
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      decoration: BoxDecoration(
                        color: p.line,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (busy)
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.4, color: AppColors.brand),
              )
            else if (current)
              const Icon(Icons.check_circle_rounded, color: AppColors.brand, size: 22),
          ],
        ),
      ),
    );
  }
}

/// куда слать дамп: адрес компьютера с приёмником. пустой адрес - в буфер
class _DumpTargetSheet extends StatefulWidget {
  final String initial;
  const _DumpTargetSheet({required this.initial});

  @override
  State<_DumpTargetSheet> createState() => _DumpTargetSheetState();
}

class _DumpTargetSheetState extends State<_DumpTargetSheet> {
  late final _ctrl = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Дамп страниц кабинета',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: p.ink)),
          const SizedBox(height: 6),
          Text('Адрес компьютера в этой же wi-fi сети, его печатает приёмник при запуске',
              style: TextStyle(fontSize: 13, color: p.inkMute, height: 1.35)),
          const SizedBox(height: 14),
          TextField(
            controller: _ctrl,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(hintText: '192.168.1.10:8787'),
            onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 48,
            child: FilledButton(
              onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()),
              child: const Text('Отправить'),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 48,
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(''),
              child: const Text('Только скопировать'),
            ),
          ),
        ],
      ),
    );
  }
}
