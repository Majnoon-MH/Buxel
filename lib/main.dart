import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:persian_datetime_picker/persian_datetime_picker.dart';
import 'package:shamsi_date/shamsi_date.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'calendar/buxel_calendar.dart';
import 'l10n/app_strings.dart';

String tr(BuildContext context, String value) =>
    translateText(Localizations.localeOf(context).languageCode, value);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = BudgetStore();
  await store.load();
  runApp(BuxelApp(store: store));
}

// -----------------------------------------------------------------------------
// Domain model and local persistence
// -----------------------------------------------------------------------------

enum TransactionType { income, expense }

extension TransactionTypeLabel on TransactionType {
  String get label => this == TransactionType.income ? 'Income' : 'Expense';
  String get sign => this == TransactionType.income ? '+' : '−';
}

class BudgetTransaction {
  const BudgetTransaction({
    required this.id,
    required this.date,
    required this.category,
    required this.description,
    required this.amount,
    required this.type,
  });

  final String id;
  final DateTime date;
  final String category;
  final String description;
  final double amount;
  final TransactionType type;

  Map<String, Object?> toJson() => {
        'id': id,
        'date': date.toIso8601String(),
        'category': category,
        'description': description,
        'amount': amount,
        'type': type.name,
      };

  factory BudgetTransaction.fromJson(Map<String, dynamic> json) {
    final parsedDate = DateTime.tryParse('${json['date'] ?? ''}') ?? DateTime.now();
    final parsedType = '${json['type'] ?? 'expense'}' == 'income'
        ? TransactionType.income
        : TransactionType.expense;
    return BudgetTransaction(
      id: '${json['id'] ?? DateTime.now().microsecondsSinceEpoch}',
      date: parsedDate,
      category: '${json['category'] ?? 'Uncategorized'}',
      description: '${json['description'] ?? ''}',
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
      type: parsedType,
    );
  }
}

class MonthlyTotals {
  const MonthlyTotals({
    required this.income,
    required this.expenses,
  });

  final double income;
  final double expenses;

  double get savings => income - expenses;
  double get savingsPercent => income == 0 ? 0 : savings / income * 100;
}

class BudgetStore extends ChangeNotifier {
  static const _transactionsKey = 'buxel_transactions_v1';
  static const _currencyKey = 'buxel_currency_label_v1';
  static const _themeKey = 'buxel_theme_mode_v1';
  static const _languageKey = 'buxel_language_code_v1';

  List<BudgetTransaction> _transactions = [];
  String _currencyLabel = '';
  ThemeMode _themeMode = ThemeMode.system;
  String _languageCode = 'en';
  SharedPreferences? _preferences;

  List<BudgetTransaction> get transactions => List.unmodifiable(_transactions);
  String get currencyLabel => _currencyLabel;
  ThemeMode get themeMode => _themeMode;
  String get languageCode => _languageCode;

  Future<void> load() async {
    _preferences = await SharedPreferences.getInstance();
    final raw = _preferences!.getString(_transactionsKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as List<dynamic>;
        _transactions = decoded
            .whereType<Map<String, dynamic>>()
            .map(BudgetTransaction.fromJson)
            .toList();
      } catch (_) {
        // A damaged local cache should not prevent the app from opening.
        _transactions = [];
      }
    }
    _currencyLabel = _preferences!.getString(_currencyKey) ?? '';
    final savedTheme = _preferences!.getString(_themeKey) ?? 'system';
    _themeMode = ThemeMode.values.firstWhere(
      (mode) => mode.name == savedTheme,
      orElse: () => ThemeMode.system,
    );
    final savedLanguage = _preferences!.getString(_languageKey) ?? 'en';
    _languageCode = savedLanguage == 'fa' ? 'fa' : 'en';
  }

  Future<void> _persistTransactions() async {
    final prefs = _preferences;
    if (prefs == null) return;
    await prefs.setString(
      _transactionsKey,
      jsonEncode(_transactions.map((item) => item.toJson()).toList()),
    );
  }

  void addTransaction(BudgetTransaction item) {
    _transactions = [..._transactions, item];
    unawaited(_persistTransactions());
    notifyListeners();
  }

  void updateTransaction(BudgetTransaction item) {
    _transactions = _transactions.map((old) => old.id == item.id ? item : old).toList();
    unawaited(_persistTransactions());
    notifyListeners();
  }

  void deleteTransaction(String id) {
    _transactions = _transactions.where((item) => item.id != id).toList();
    unawaited(_persistTransactions());
    notifyListeners();
  }

  void setCurrencyLabel(String value) {
    _currencyLabel = value.trim();
    final prefs = _preferences;
    if (prefs != null) unawaited(prefs.setString(_currencyKey, _currencyLabel));
    notifyListeners();
  }

  void setThemeMode(ThemeMode value) {
    _themeMode = value;
    final prefs = _preferences;
    if (prefs != null) unawaited(prefs.setString(_themeKey, value.name));
    notifyListeners();
  }

  void setLanguageCode(String value) {
    _languageCode = value == 'fa' ? 'fa' : 'en';
    final prefs = _preferences;
    if (prefs != null) unawaited(prefs.setString(_languageKey, _languageCode));
    notifyListeners();
  }

  Future<void> clearAllTransactions() async {
    _transactions = [];
    await _persistTransactions();
    notifyListeners();
  }

  MonthlyTotals totalsForMonth(int year, int month, {bool jalali = false}) {
    var income = 0.0;
    var expenses = 0.0;
    for (final item in _transactions) {
      if (BuxelCalendar.yearOf(item.date, jalali: jalali) != year ||
          BuxelCalendar.monthOf(item.date, jalali: jalali) != month) continue;
      if (item.type == TransactionType.income) {
        income += item.amount;
      } else {
        expenses += item.amount;
      }
    }
    return MonthlyTotals(income: income, expenses: expenses);
  }

  List<MonthlyTotals> totalsForYear(int year, {bool jalali = false}) => List.generate(
        12,
        (index) => totalsForMonth(year, index + 1, jalali: jalali),
      );

  List<BudgetTransaction> transactionsForMonth(int year, int month, {bool jalali = false}) {
    final result = _transactions
        .where((item) =>
            BuxelCalendar.yearOf(item.date, jalali: jalali) == year &&
            BuxelCalendar.monthOf(item.date, jalali: jalali) == month)
        .toList();
    result.sort((a, b) => b.date.compareTo(a.date));
    return result;
  }

  List<BudgetTransaction> transactionsForYear(int year, {bool jalali = false}) {
    final result = _transactions
        .where((item) => BuxelCalendar.yearOf(item.date, jalali: jalali) == year)
        .toList();
    result.sort((a, b) => b.date.compareTo(a.date));
    return result;
  }

  List<int> yearOptionsFor(String languageCode) {
    final jalali = BuxelCalendar.usesJalali(languageCode);
    final now = jalali ? Jalali.now().year : DateTime.now().year;
    final years = <int>{now};
    for (var offset = 1; offset <= 5; offset++) {
      years.add(now - offset);
      years.add(now + offset);
    }
    for (final item in _transactions) {
      years.add(BuxelCalendar.yearOf(item.date, jalali: jalali));
    }
    final result = years.toList()..sort((a, b) => b.compareTo(a));
    return result;
  }
}

// -----------------------------------------------------------------------------
// Theme and app shell
// -----------------------------------------------------------------------------

class BuxelApp extends StatelessWidget {
  const BuxelApp({super.key, required this.store});
  final BudgetStore store;

  static const _seed = Color(0xFF547B70);

  ThemeData _lightTheme() {
    final scheme = ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: Brightness.light,
    ).copyWith(
      primary: _seed,
      surface: const Color(0xFFFFFEFA),
      secondary: const Color(0xFF8A9F92),
      tertiary: const Color(0xFFB88C58),
      error: const Color(0xFFB65D55),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFFF3F5EF),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFFF3F5EF),
        foregroundColor: Color(0xFF25342F),
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      dividerColor: const Color(0xFFE5E9E1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: _seed, width: 1.6),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  ThemeData _darkTheme() {
    final scheme = ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: Brightness.dark,
    ).copyWith(
      primary: const Color(0xFF9ABFB0),
      surface: const Color(0xFF202C28),
      secondary: const Color(0xFFA8B9AE),
      tertiary: const Color(0xFFD4AD78),
      error: const Color(0xFFE18C82),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFF151E1B),
      dividerColor: const Color(0xFF33413B),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: store,
        builder: (context, _) => MaterialApp(
          title: 'Buxel',
          debugShowCheckedModeBanner: false,
          locale: Locale(store.languageCode),
          supportedLocales: const [Locale('en'), Locale('fa')],
          localizationsDelegates: const [
            PersianMaterialLocalizations.delegate,
            PersianCupertinoLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: _lightTheme(),
          darkTheme: _darkTheme(),
          themeMode: store.themeMode,
          home: BuxelShell(store: store),
        ),
      );
}

class BuxelShell extends StatefulWidget {
  const BuxelShell({super.key, required this.store});
  final BudgetStore store;

  @override
  State<BuxelShell> createState() => _BuxelShellState();
}

class _BuxelShellState extends State<BuxelShell> {
  int _selectedPage = 0;
  late int _selectedMonth;
  late int _selectedYear;
  late String _selectionLanguageCode;

  @override
  void initState() {
    super.initState();
    _selectionLanguageCode = widget.store.languageCode;
    final nowParts = BuxelCalendar.partsFor(DateTime.now(), _selectionLanguageCode);
    _selectedMonth = nowParts.month;
    _selectedYear = nowParts.year;
  }

  void _syncCalendarSelection() {
    final nextLanguage = widget.store.languageCode;
    if (nextLanguage == _selectionLanguageCode) return;
    final anchor = BuxelCalendar.middleOfPeriod(
      _selectedYear,
      _selectedMonth,
      _selectionLanguageCode,
    );
    final nextParts = BuxelCalendar.partsFor(anchor, nextLanguage);
    _selectedYear = nextParts.year;
    _selectedMonth = nextParts.month;
    _selectionLanguageCode = nextLanguage;
  }

  void _openEditor([BudgetTransaction? existing]) {
    TransactionEditor.show(context, widget.store, existing: existing);
  }

  Widget _pageContent() {
    switch (_selectedPage) {
      case 1:
        return TransactionsScreen(
          key: const ValueKey('transactions'),
          store: widget.store,
          year: _selectedYear,
          month: _selectedMonth,
          onYearChanged: (value) => setState(() => _selectedYear = value),
          onMonthChanged: (value) => setState(() => _selectedMonth = value),
          onAdd: () => _openEditor(),
          onEdit: _openEditor,
        );
      case 2:
        return ChartsScreen(
          key: const ValueKey('charts'),
          store: widget.store,
          year: _selectedYear,
          onYearChanged: (value) => setState(() => _selectedYear = value),
        );
      case 3:
        return SettingsScreen(key: const ValueKey('settings'), store: widget.store);
      default:
        return DashboardScreen(
          key: const ValueKey('dashboard'),
          store: widget.store,
          year: _selectedYear,
          month: _selectedMonth,
          onYearChanged: (value) => setState(() => _selectedYear = value),
          onMonthChanged: (value) => setState(() => _selectedMonth = value),
          onAdd: () => _openEditor(),
          onSeeAll: () => setState(() => _selectedPage = 1),
          onEdit: _openEditor,
        );
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.store,
        builder: (context, _) => LayoutBuilder(
          builder: (context, constraints) {
            _syncCalendarSelection();
            final wide = constraints.maxWidth >= 860;
            final page = _pageContent();
            return Scaffold(
            body: SafeArea(
              child: Row(
                children: [
                  if (wide) _DesktopSidebar(selectedPage: _selectedPage, onSelect: (i) => setState(() => _selectedPage = i)),
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1320),
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          child: page,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            bottomNavigationBar: wide
                ? null
                : NavigationBar(
                    selectedIndex: _selectedPage,
                    onDestinationSelected: (index) => setState(() => _selectedPage = index),
                    destinations: [
                      NavigationDestination(icon: const Icon(Icons.space_dashboard_outlined), selectedIcon: const Icon(Icons.space_dashboard_rounded), label: tr(context, 'Overview')),
                      NavigationDestination(icon: const Icon(Icons.receipt_long_outlined), selectedIcon: const Icon(Icons.receipt_long_rounded), label: tr(context, 'Transactions')),
                      NavigationDestination(icon: const Icon(Icons.insights_outlined), selectedIcon: const Icon(Icons.insights_rounded), label: tr(context, 'Charts')),
                      NavigationDestination(icon: const Icon(Icons.tune_outlined), selectedIcon: const Icon(Icons.tune_rounded), label: tr(context, 'Settings')),
                    ],
                  ),
            floatingActionButton: !wide && _selectedPage == 1
                ? FloatingActionButton.extended(
                    onPressed: () => _openEditor(),
                    icon: const Icon(Icons.add_rounded),
                    label: Text(tr(context, 'Add transaction')) ,
                  )
                : null,
            );
          },
        ),
      );
}

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar({required this.selectedPage, required this.onSelect});
  final int selectedPage;
  final ValueChanged<int> onSelect;

  static const _items = [
    (Icons.space_dashboard_outlined, Icons.space_dashboard_rounded, 'Overview'),
    (Icons.receipt_long_outlined, Icons.receipt_long_rounded, 'Transactions'),
    (Icons.insights_outlined, Icons.insights_rounded, 'Charts'),
    (Icons.tune_outlined, Icons.tune_rounded, 'Settings'),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: 236,
      decoration: BoxDecoration(
        color: colors.surface,
        border: BorderDirectional(end: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _BrandHeader(),
          const SizedBox(height: 34),
          Text(tr(context, 'WORKSPACE'), style: Theme.of(context).textTheme.labelSmall?.copyWith(letterSpacing: 1.3, color: colors.onSurfaceVariant, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          ...List.generate(_items.length, (index) {
            final item = _items[index];
            final selected = selectedPage == index;
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => onSelect(index),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
                  decoration: BoxDecoration(
                    color: selected ? colors.primaryContainer : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Icon(selected ? item.$2 : item.$1, size: 20, color: selected ? colors.onPrimaryContainer : colors.onSurfaceVariant),
                      const SizedBox(width: 12),
                      Text(tr(context, item.$3), style: TextStyle(fontWeight: selected ? FontWeight.w700 : FontWeight.w500, color: selected ? colors.onPrimaryContainer : colors.onSurfaceVariant)),
                    ],
                  ),
                ),
              ),
            );
          }),
          const Spacer(),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: colors.surfaceContainerHighest.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(16)),
            child: Row(
              children: [
                Icon(Icons.shield_outlined, color: colors.onSurfaceVariant, size: 18),
                const SizedBox(width: 9),
                Expanded(child: Text(tr(context, 'Your budget stays on this device.'), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BrandHeader extends StatelessWidget {
  const _BrandHeader();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(color: colors.primaryContainer, borderRadius: BorderRadius.circular(13)),
          padding: const EdgeInsets.all(5),
          child: Image.asset('assets/branding/buxel_android.png', fit: BoxFit.contain),
        ),
        const SizedBox(width: 11),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Buxel', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5)),
            Text(tr(context, 'PERSONAL BUDGET'), style: Theme.of(context).textTheme.labelSmall?.copyWith(letterSpacing: 1.1, color: colors.onSurfaceVariant, fontSize: 9)),
          ],
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Shared widgets and formatting helpers
// -----------------------------------------------------------------------------

String formatDate(DateTime date, String languageCode) {
  if (BuxelCalendar.usesJalali(languageCode)) {
    final jalali = Jalali.fromDateTime(date);
    final month = monthNamesFor(languageCode)[jalali.month - 1];
    return localizeDigits('${jalali.day} $month ${jalali.year}', languageCode);
  }
  return localizeDigits('${date.day} ${shortMonthFor(date.month, languageCode)} ${date.year}', languageCode);
}

String formatNumber(double value, {String languageCode = 'en'}) {
  final negative = value < 0;
  final fixed = value.abs().toStringAsFixed(2).split('.');
  final whole = fixed[0].replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  final decimals = fixed[1].replaceFirst(RegExp(r'0+$'), '');
  final formatted = '${negative ? '−' : ''}$whole${decimals.isEmpty ? '' : '.$decimals'}';
  return localizeDigits(formatted, languageCode);
}

String formatMoney(double value, String currency, {String languageCode = 'en'}) {
  final amount = formatNumber(value, languageCode: languageCode);
  return currency.trim().isEmpty ? amount : '${currency.trim()} $amount';
}

String formatPercent(double value, {String languageCode = 'en'}) =>
    localizeDigits('${value.toStringAsFixed(1)}%', languageCode);

class PageHeading extends StatelessWidget {
  const PageHeading({super.key, required this.title, required this.subtitle, this.trailing});
  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.6)),
                  const SizedBox(height: 4),
                  Text(subtitle, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      );
}

class YearPicker extends StatelessWidget {
  const YearPicker({super.key, required this.store, required this.value, required this.onChanged});
  final BudgetStore store;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: store.yearOptionsFor(store.languageCode).contains(value)
              ? value
              : (BuxelCalendar.usesJalali(store.languageCode) ? Jalali.now().year : DateTime.now().year),
          borderRadius: BorderRadius.circular(14),
          items: store.yearOptionsFor(store.languageCode).map((year) => DropdownMenuItem(value: year, child: Text(localizeDigits('$year', store.languageCode)))).toList(),
          onChanged: (year) { if (year != null) onChanged(year); },
        ),
      );
}

class MonthPicker extends StatelessWidget {
  const MonthPicker({super.key, required this.value, required this.onChanged, this.allowAll = false});
  final int? value;
  final ValueChanged<int?> onChanged;
  final bool allowAll;

  @override
  Widget build(BuildContext context) {
    final months = monthNamesFor(Localizations.localeOf(context).languageCode);
    final items = <DropdownMenuItem<int?>>[];
    if (allowAll) items.add(DropdownMenuItem<int?>(value: null, child: Text(tr(context, 'All months'))));
    items.addAll(List.generate(12, (index) => DropdownMenuItem<int?>(value: index + 1, child: Text(months[index]))));
    return DropdownButtonHideUnderline(
      child: DropdownButton<int?>(
        value: value,
        borderRadius: BorderRadius.circular(14),
        items: items,
        onChanged: onChanged,
      ),
    );
  }
}

class SurfaceCard extends StatelessWidget {
  const SurfaceCard({super.key, required this.child, this.padding = const EdgeInsets.all(18), this.width});
  final Widget child;
  final EdgeInsets padding;
  final double? width;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        padding: padding,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: 0.7)),
        ),
        child: child,
      );
}

class SummaryCard extends StatelessWidget {
  const SummaryCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.tint,
    required this.detail,
  });
  final String title;
  final String value;
  final IconData icon;
  final Color tint;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(width: 36, height: 36, decoration: BoxDecoration(color: tint.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(12)), child: Icon(icon, size: 19, color: tint)),
              const Spacer(),
              Text(detail, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 18),
          Text(title, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant)),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(value, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.6, color: colors.onSurface)),
          ),
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.action});
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 62, height: 62, decoration: BoxDecoration(color: Theme.of(context).colorScheme.primaryContainer, shape: BoxShape.circle), child: Icon(icon, size: 29, color: Theme.of(context).colorScheme.onPrimaryContainer)),
              const SizedBox(height: 14),
              Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              ConstrainedBox(constraints: const BoxConstraints(maxWidth: 300), child: Text(message, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant))),
              if (action != null) ...[const SizedBox(height: 16), action!],
            ],
          ),
        ),
      );
}

// -----------------------------------------------------------------------------
// Dashboard
// -----------------------------------------------------------------------------

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({
    super.key,
    required this.store,
    required this.year,
    required this.month,
    required this.onYearChanged,
    required this.onMonthChanged,
    required this.onAdd,
    required this.onSeeAll,
    required this.onEdit,
  });

  final BudgetStore store;
  final int year;
  final int month;
  final ValueChanged<int> onYearChanged;
  final ValueChanged<int> onMonthChanged;
  final VoidCallback onAdd;
  final VoidCallback onSeeAll;
  final ValueChanged<BudgetTransaction> onEdit;

  @override
  Widget build(BuildContext context) {
    final jalali = BuxelCalendar.usesJalali(store.languageCode);
    final totals = store.totalsForMonth(year, month, jalali: jalali);
    final transactions = store.transactionsForMonth(year, month, jalali: jalali);
    final yearRows = store.totalsForYear(year, jalali: jalali);
    final colors = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      key: const PageStorageKey('dashboard-scroll'),
      padding: const EdgeInsets.fromLTRB(22, 24, 22, 34),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PageHeading(
            title: tr(context, 'Overview'),
            subtitle: tr(context, 'A clear view of where your money goes.'),
            trailing: YearPicker(store: store, value: year, onChanged: onYearChanged),
          ),
          SurfaceCard(
            padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
            child: Row(
              children: [
                Icon(Icons.calendar_month_rounded, color: colors.primary),
                const SizedBox(width: 8),
                MonthPicker(value: month, onChanged: (value) { if (value != null) onMonthChanged(value); }),
                const Spacer(),
                if (MediaQuery.of(context).size.width < 420)
                  IconButton(tooltip: tr(context, 'Add transaction'), onPressed: onAdd, icon: const Icon(Icons.add_circle_outline_rounded))
                else
                  TextButton.icon(onPressed: onAdd, icon: const Icon(Icons.add_rounded, size: 18), label: Text(tr(context, 'Add entry'))),
              ],
            ),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 950 ? 3 : constraints.maxWidth >= 560 ? 2 : 1;
              final gap = 12.0;
              final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  SizedBox(width: width, child: SummaryCard(title: tr(context, 'Income'), value: formatMoney(totals.income, store.currencyLabel, languageCode: store.languageCode), icon: Icons.south_west_rounded, tint: const Color(0xFF5D927B), detail: monthNamesFor(store.languageCode)[month - 1])),
                  SizedBox(width: width, child: SummaryCard(title: tr(context, 'Expenses'), value: formatMoney(totals.expenses, store.currencyLabel, languageCode: store.languageCode), icon: Icons.north_east_rounded, tint: const Color(0xFFBE786B), detail: monthNamesFor(store.languageCode)[month - 1])),
                  SizedBox(width: width, child: SummaryCard(title: tr(context, 'Savings'), value: formatMoney(totals.savings, store.currencyLabel, languageCode: store.languageCode), icon: Icons.savings_outlined, tint: const Color(0xFFB58B55), detail: tr(context, 'Income − expenses'))),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(tr(context, 'Savings rate'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
                    Text(formatPercent(totals.savingsPercent, languageCode: store.languageCode), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, color: totals.savings >= 0 ? const Color(0xFF5D927B) : colors.error)),
                  ],
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: LinearProgressIndicator(
                    minHeight: 9,
                    value: (totals.income == 0 ? 0 : totals.savingsPercent / 100).clamp(0, 1).toDouble(),
                    backgroundColor: colors.surfaceContainerHighest,
                    color: totals.savings >= 0 ? colors.primary : colors.error,
                  ),
                ),
                const SizedBox(height: 8),
                Text(tr(context, totals.income == 0 ? 'Add income to calculate your savings rate.' : 'The percentage of this month’s income remaining after expenses.'), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
              ],
            ),
          ),
          const SizedBox(height: 20),
          SurfaceCard(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${tr(context, 'Monthly budget')} · ${localizeDigits('$year', store.languageCode)}', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(tr(context, 'Select a month to update the overview above.'), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    showCheckboxColumn: false,
                    columnSpacing: 24,
                    headingRowHeight: 42,
                    dataRowMinHeight: 44,
                    dataRowMaxHeight: 52,
                    columns: [
                      DataColumn(label: Text(tr(context, 'Month'))),
                      DataColumn(label: Text(tr(context, 'Income')), numeric: true),
                      DataColumn(label: Text(tr(context, 'Expenses')), numeric: true),
                      DataColumn(label: Text(tr(context, 'Savings')), numeric: true),
                      DataColumn(label: Text(tr(context, 'Savings %')), numeric: true),
                    ],
                    rows: List.generate(12, (index) {
                      final rowMonth = index + 1;
                      final row = yearRows[index];
                      return DataRow(
                        selected: rowMonth == month,
                        onSelectChanged: (_) => onMonthChanged(rowMonth),
                        cells: [
                          DataCell(Text(monthNamesFor(store.languageCode)[index])),
                          DataCell(Text(formatMoney(row.income, store.currencyLabel, languageCode: store.languageCode))),
                          DataCell(Text(formatMoney(row.expenses, store.currencyLabel, languageCode: store.languageCode))),
                          DataCell(Text(formatMoney(row.savings, store.currencyLabel, languageCode: store.languageCode))),
                          DataCell(Text(formatPercent(row.savingsPercent, languageCode: store.languageCode))),
                        ],
                      );
                    }),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(child: Text(tr(context, 'Recent transactions'), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3))),
              TextButton(onPressed: onSeeAll, child: Text(tr(context, 'View all'))),
            ],
          ),
          const SizedBox(height: 8),
          SurfaceCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: transactions.isEmpty
                ? EmptyState(icon: Icons.receipt_long_outlined, title: tr(context, 'No entries for {month} yet').replaceAll('{month}', monthNamesFor(store.languageCode)[month - 1]), message: tr(context, 'Add an income or expense to start building your monthly picture.'), action: FilledButton.icon(onPressed: onAdd, icon: const Icon(Icons.add_rounded), label: Text(tr(context, 'Add first entry'))))
                : Column(
                    children: [
                      for (final item in transactions.take(5)) ...[
                        TransactionTile(item: item, currency: store.currencyLabel, languageCode: store.languageCode, onTap: () => onEdit(item)),
                        if (item != transactions.take(5).last) Divider(height: 1, color: Theme.of(context).dividerColor),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Transactions list and editor
// -----------------------------------------------------------------------------

class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({
    super.key,
    required this.store,
    required this.year,
    required this.month,
    required this.onYearChanged,
    required this.onMonthChanged,
    required this.onAdd,
    required this.onEdit,
  });
  final BudgetStore store;
  final int year;
  final int month;
  final ValueChanged<int> onYearChanged;
  final ValueChanged<int> onMonthChanged;
  final VoidCallback onAdd;
  final ValueChanged<BudgetTransaction> onEdit;

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  int? _monthFilter;
  String _typeFilter = 'All';
  String _search = '';
  late String _filterCalendarLanguage;

  @override
  void initState() {
    super.initState();
    _monthFilter = widget.month;
    _filterCalendarLanguage = widget.store.languageCode;
  }

  @override
  void didUpdateWidget(covariant TransactionsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_filterCalendarLanguage != widget.store.languageCode) {
      _monthFilter = widget.month;
      _filterCalendarLanguage = widget.store.languageCode;
    }
  }

  Future<void> _delete(BudgetTransaction item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr(context, 'Delete transaction?')) ,
        content: Text(tr(context, '“{category}” will be permanently removed from this device.').replaceAll('{category}', item.category)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr(context, 'Cancel'))),
          FilledButton.tonal(onPressed: () => Navigator.pop(context, true), child: Text(tr(context, 'Delete'))),
        ],
      ),
    );
    if (confirmed == true) widget.store.deleteTransaction(item.id);
  }

  @override
  Widget build(BuildContext context) {
    final jalali = BuxelCalendar.usesJalali(widget.store.languageCode);
    final all = _monthFilter == null
        ? widget.store.transactionsForYear(widget.year, jalali: jalali)
        : widget.store.transactionsForMonth(widget.year, _monthFilter!, jalali: jalali);
    final filtered = all.where((item) {
      final matchesType = _typeFilter == 'All' || item.type.label == _typeFilter;
      final query = _search.trim().toLowerCase();
      final matchesSearch = query.isEmpty || item.category.toLowerCase().contains(query) || item.description.toLowerCase().contains(query);
      return matchesType && matchesSearch;
    }).toList();
    final yearTotals = widget.store.totalsForYear(widget.year, jalali: jalali).fold<MonthlyTotals>(
      const MonthlyTotals(income: 0, expenses: 0),
      (previous, current) => MonthlyTotals(income: previous.income + current.income, expenses: previous.expenses + current.expenses),
    );
    final colors = Theme.of(context).colorScheme;

    return SingleChildScrollView(
      key: const PageStorageKey('transactions-scroll'),
      padding: const EdgeInsets.fromLTRB(22, 24, 22, 34),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PageHeading(
            title: tr(context, 'Transactions'),
            subtitle: tr(context, 'Every income and expense, in one place.'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                YearPicker(store: widget.store, value: widget.year, onChanged: widget.onYearChanged),
                if (MediaQuery.of(context).size.width >= 860) ...[
                  const SizedBox(width: 8),
                  FilledButton.icon(onPressed: widget.onAdd, icon: const Icon(Icons.add_rounded, size: 18), label: Text(tr(context, 'Add entry'))),
                ],
              ],
            ),
          ),
          LayoutBuilder(builder: (context, constraints) {
            final columns = constraints.maxWidth > 700 ? 3 : 1;
            final gap = 10.0;
            final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                SizedBox(width: width, child: SummaryCard(title: tr(context, 'Income'), value: formatMoney(yearTotals.income, widget.store.currencyLabel, languageCode: widget.store.languageCode), icon: Icons.south_west_rounded, tint: const Color(0xFF5D927B), detail: tr(context, 'Total for {year}').replaceAll('{year}', localizeDigits('${widget.year}', widget.store.languageCode)))),
                SizedBox(width: width, child: SummaryCard(title: tr(context, 'Expenses'), value: formatMoney(yearTotals.expenses, widget.store.currencyLabel, languageCode: widget.store.languageCode), icon: Icons.north_east_rounded, tint: const Color(0xFFBE786B), detail: tr(context, 'Total for {year}').replaceAll('{year}', localizeDigits('${widget.year}', widget.store.languageCode)))),
                SizedBox(width: width, child: SummaryCard(title: tr(context, 'Net savings'), value: formatMoney(yearTotals.savings, widget.store.currencyLabel, languageCode: widget.store.languageCode), icon: Icons.savings_outlined, tint: const Color(0xFFB58B55), detail: tr(context, 'Total for {year}').replaceAll('{year}', localizeDigits('${widget.year}', widget.store.languageCode)))),
              ],
            );
          }),
          const SizedBox(height: 18),
          SurfaceCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                Row(
                  children: [
                    Icon(Icons.filter_list_rounded, color: colors.primary),
                    const SizedBox(width: 8),
                    Text(tr(context, 'Filter entries'), style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const Spacer(),
                    MonthPicker(value: _monthFilter, allowAll: true, onChanged: (value) {
                      setState(() => _monthFilter = value);
                      if (value != null) widget.onMonthChanged(value);
                    }),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: tr(context, 'Search category or description'), isDense: true),
                  onChanged: (value) => setState(() => _search = value),
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Wrap(
                    spacing: 8,
                    children: [
                      for (final filter in ['All', 'Income', 'Expense'])
                        ChoiceChip(label: Text(tr(context, filter)), selected: _typeFilter == filter, onSelected: (_) => setState(() => _typeFilter = filter)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SurfaceCard(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 4),
            child: filtered.isEmpty
                ? EmptyState(
                    icon: Icons.search_off_rounded,
                    title: tr(context, all.isEmpty ? 'No transactions yet' : 'No matching transactions'),
                    message: tr(context, all.isEmpty ? 'Add your first entry to see your budget take shape.' : 'Try another month, type, or search term.'),
                    action: all.isEmpty ? FilledButton.icon(onPressed: widget.onAdd, icon: const Icon(Icons.add_rounded), label: Text(tr(context, 'Add transaction'))) : null,
                  )
                : Column(
                    children: [
                      for (final item in filtered) ...[
                        Row(
                          children: [
                            Expanded(child: TransactionTile(item: item, currency: widget.store.currencyLabel, languageCode: widget.store.languageCode, onTap: () => widget.onEdit(item))),
                            PopupMenuButton<String>(
                              tooltip: tr(context, 'Transaction actions'),
                              onSelected: (value) {
                                if (value == 'edit') widget.onEdit(item);
                                if (value == 'delete') _delete(item);
                              },
                              itemBuilder: (context) => [
                                PopupMenuItem(value: 'edit', child: ListTile(dense: true, leading: const Icon(Icons.edit_outlined), title: Text(tr(context, 'Edit')))),
                                PopupMenuItem(value: 'delete', child: ListTile(dense: true, leading: const Icon(Icons.delete_outline), title: Text(tr(context, 'Delete')))),
                              ],
                            ),
                          ],
                        ),
                        if (item != filtered.last) Divider(height: 1, color: Theme.of(context).dividerColor),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class TransactionTile extends StatelessWidget {
  const TransactionTile({super.key, required this.item, required this.currency, required this.languageCode, this.onTap});
  final BudgetTransaction item;
  final String currency;
  final String languageCode;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isIncome = item.type == TransactionType.income;
    final tint = isIncome ? const Color(0xFF5D927B) : const Color(0xFFBE786B);
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Container(width: 40, height: 40, decoration: BoxDecoration(color: tint.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(13)), child: Icon(isIncome ? Icons.south_west_rounded : Icons.north_east_rounded, color: tint, size: 20)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.category == 'Uncategorized' ? tr(context, 'Uncategorized') : item.category, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 3),
                  Text(item.description.isEmpty ? formatDate(item.date, languageCode) : '${item.description} · ${formatDate(item.date, languageCode)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 150),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: Text('${item.type.sign}${formatMoney(item.amount, currency, languageCode: languageCode)}', style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800, color: tint)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class TransactionEditor extends StatefulWidget {
  const TransactionEditor({super.key, required this.store, this.existing});
  final BudgetStore store;
  final BudgetTransaction? existing;

  static Future<void> show(BuildContext context, BudgetStore store, {BudgetTransaction? existing}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: TransactionEditor(store: store, existing: existing),
      ),
    );
  }

  @override
  State<TransactionEditor> createState() => _TransactionEditorState();
}

class _TransactionEditorState extends State<TransactionEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _categoryController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _amountController;
  late DateTime _date;
  late TransactionType _type;

  @override
  void initState() {
    super.initState();
    final item = widget.existing;
    _categoryController = TextEditingController(text: item?.category ?? '');
    _descriptionController = TextEditingController(text: item?.description ?? '');
    _amountController = TextEditingController(text: item == null ? '' : formatNumber(item.amount, languageCode: widget.store.languageCode).replaceAll(',', ''));
    _date = item?.date ?? DateTime.now();
    _type = item?.type ?? TransactionType.expense;
  }

  @override
  void dispose() {
    _categoryController.dispose();
    _descriptionController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _chooseDate() async {
    if (BuxelCalendar.usesJalali(widget.store.languageCode)) {
      final picked = await showPersianDatePicker(
        context: context,
        initialDate: Jalali.fromDateTime(_date),
        firstDate: Jalali.fromDateTime(DateTime(1970, 1, 1)),
        lastDate: Jalali.fromDateTime(DateTime(2100, 12, 31)),
        currentDate: Jalali.now(),
        locale: const Locale('fa', 'IR'),
        textDirection: TextDirection.rtl,
        helpText: 'انتخاب تاریخ',
        cancelText: 'لغو',
        confirmText: 'تأیید',
      );
      if (!mounted) return;
      if (picked != null) setState(() => _date = picked.toDateTime());
      return;
    }

    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(1970),
      lastDate: DateTime(2100),
    );
    if (!mounted) return;
    if (picked != null) setState(() => _date = picked);
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final amount = double.parse(normalizeDigits(_amountController.text.trim()).replaceAll(',', '.'));
    final old = widget.existing;
    final item = BudgetTransaction(
      id: old?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
      date: DateTime(_date.year, _date.month, _date.day),
      category: _categoryController.text.trim(),
      description: _descriptionController.text.trim(),
      amount: amount,
      type: _type,
    );
    if (old == null) {
      widget.store.addTransaction(item);
    } else {
      widget.store.updateTransaction(item);
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 28),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: colors.outlineVariant, borderRadius: BorderRadius.circular(5)))),
              const SizedBox(height: 18),
              Text(tr(context, widget.existing == null ? 'Add transaction' : 'Edit transaction'), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 18),
              SegmentedButton<TransactionType>(
                segments: [
                  ButtonSegment(value: TransactionType.expense, label: Text(tr(context, 'Expense')), icon: const Icon(Icons.north_east_rounded)),
                  ButtonSegment(value: TransactionType.income, label: Text(tr(context, 'Income')), icon: const Icon(Icons.south_west_rounded)),
                ],
                selected: {_type},
                onSelectionChanged: (value) => setState(() => _type = value.first),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _amountController,
                autofocus: false,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9۰-۹٠-٩.,٫٬]'))],
                decoration: InputDecoration(labelText: '${tr(context, 'Amount')}${widget.store.currencyLabel.isEmpty ? '' : ' (${widget.store.currencyLabel})'}', prefixIcon: const Icon(Icons.payments_outlined), hintText: localizeDigits('0.00', widget.store.languageCode)),
                validator: (value) {
                  final parsed = double.tryParse(normalizeDigits((value ?? '').trim()).replaceAll(',', '.'));
                  if (parsed == null || parsed <= 0) return tr(context, 'Enter an amount greater than zero');
                  return null;
                },
              ),
              const SizedBox(height: 13),
              TextFormField(
                controller: _categoryController,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: tr(context, 'Category'), prefixIcon: const Icon(Icons.sell_outlined), hintText: tr(context, 'e.g. Groceries, Salary, Rent')) ,
                validator: (value) => (value == null || value.trim().isEmpty) ? tr(context, 'Enter a category') : null,
              ),
              const SizedBox(height: 13),
              TextFormField(
                controller: _descriptionController,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: tr(context, 'Description (optional)'), prefixIcon: const Icon(Icons.notes_rounded)),
                maxLines: 2,
                minLines: 1,
              ),
              const SizedBox(height: 13),
              OutlinedButton.icon(
                onPressed: _chooseDate,
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(formatDate(_date, widget.store.languageCode)),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), alignment: AlignmentDirectional.centerStart),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.check_rounded),
                  label: Text(tr(context, widget.existing == null ? 'Save transaction' : 'Save changes')) ,
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Charts: 12-month savings percentage and income / expenses / savings
// -----------------------------------------------------------------------------

class ChartsScreen extends StatelessWidget {
  const ChartsScreen({super.key, required this.store, required this.year, required this.onYearChanged});
  final BudgetStore store;
  final int year;
  final ValueChanged<int> onYearChanged;

  @override
  Widget build(BuildContext context) {
    final totals = store.totalsForYear(
      year,
      jalali: BuxelCalendar.usesJalali(store.languageCode),
    );
    final percentages = totals.map((item) => item.savingsPercent).toList();
    final income = totals.map((item) => item.income).toList();
    final expenses = totals.map((item) => item.expenses).toList();
    final savings = totals.map((item) => item.savings).toList();
    final isRtl = BuxelCalendar.usesJalali(store.languageCode);
    return SingleChildScrollView(
      key: const PageStorageKey('charts-scroll'),
      padding: const EdgeInsets.fromLTRB(22, 24, 22, 34),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PageHeading(title: tr(context, 'Charts'), subtitle: tr(context, 'See how your budget changes through the year.'), trailing: YearPicker(store: store, value: year, onChanged: onYearChanged)),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr(context, 'Savings percentage by month'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(tr(context, 'Savings ÷ income. Months without income are shown as 0%.'), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const SizedBox(height: 18),
                SizedBox(height: 235, width: double.infinity, child: CustomPaint(painter: SavingsChartPainter(values: percentages, colors: Theme.of(context).colorScheme, textColor: Theme.of(context).colorScheme.onSurfaceVariant, languageCode: store.languageCode, isRtl: isRtl))),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr(context, 'Income vs expenses vs savings'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(tr(context, 'Monthly totals for {year}.').replaceAll('{year}', localizeDigits('$year', store.languageCode)), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const SizedBox(height: 16),
                Row(
                  children: [
                    _LegendDot(color: const Color(0xFF668F7C), label: tr(context, 'Income')),
                    const SizedBox(width: 15),
                    _LegendDot(color: const Color(0xFFC17A6E), label: tr(context, 'Expenses')),
                    const SizedBox(width: 15),
                    _LegendDot(color: const Color(0xFFB8915D), label: tr(context, 'Savings')),
                  ],
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: 900,
                    height: 280,
                    child: CustomPaint(
                      painter: BudgetBarChartPainter(
                        income: income,
                        expenses: expenses,
                        savings: savings,
                        textColor: Theme.of(context).colorScheme.onSurfaceVariant,
                        gridColor: Theme.of(context).dividerColor,
                        languageCode: store.languageCode,
                        isRtl: isRtl,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 9, height: 9, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 6),
          Text(label, style: Theme.of(context).textTheme.labelSmall),
        ],
      );
}

void _drawText(Canvas canvas, String text, Offset offset, TextStyle style, {TextAlign align = TextAlign.left, TextDirection direction = TextDirection.ltr}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: direction,
    textAlign: align,
    maxLines: 1,
  )..layout();
  canvas.save();
  canvas.translate(offset.dx, offset.dy);
  painter.paint(canvas, Offset.zero);
  canvas.restore();
}

class SavingsChartPainter extends CustomPainter {
  SavingsChartPainter({required this.values, required this.colors, required this.textColor, required this.languageCode, required this.isRtl});
  final List<double> values;
  final ColorScheme colors;
  final Color textColor;
  final String languageCode;
  final bool isRtl;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 43.0;
    const right = 10.0;
    const top = 12.0;
    const bottom = 31.0;
    final plotWidth = size.width - left - right;
    final plotHeight = size.height - top - bottom;
    final observedMin = values.reduce((a, b) => a < b ? a : b);
    final observedMax = values.reduce((a, b) => a > b ? a : b);
    final minValue = observedMin < 0 ? observedMin : 0.0;
    final maxValue = observedMax > 100 ? observedMax : 100.0;
    final low = minValue < 0 ? minValue * 1.12 : 0.0;
    final high = maxValue * 1.08;
    final span = (high - low).abs() < 0.001 ? 1.0 : high - low;
    final grid = Paint()..color = colors.outlineVariant.withValues(alpha: 0.7)..strokeWidth = 1;
    final labelStyle = TextStyle(fontSize: 10, color: textColor);
    for (var i = 0; i <= 4; i++) {
      final y = top + plotHeight * i / 4;
      canvas.drawLine(Offset(left, y), Offset(size.width - right, y), grid);
      final tick = high - span * i / 4;
      _drawText(canvas, localizeDigits('${tick.toStringAsFixed(0)}%', languageCode), Offset(0, y - 6), labelStyle);
    }
    final points = <Offset>[];
    for (var i = 0; i < 12; i++) {
      final visualIndex = isRtl ? 11 - i : i;
      final x = left + plotWidth * visualIndex / 11;
      final y = top + (high - values[i]) / span * plotHeight;
      points.add(Offset(x, y));
      _drawText(canvas, shortMonthFor(i + 1, languageCode), Offset(x - 11, size.height - 20), labelStyle, direction: isRtl ? TextDirection.rtl : TextDirection.ltr);
    }
    final path = Path();
    if (points.isNotEmpty) {
      path.moveTo(points.first.dx, points.first.dy);
      for (var i = 1; i < points.length; i++) {
        final previous = points[i - 1];
        final current = points[i];
        final midpoint = (previous.dx + current.dx) / 2;
        path.cubicTo(midpoint, previous.dy, midpoint, current.dy, current.dx, current.dy);
      }
    }
    final linePaint = Paint()..color = colors.primary..style = PaintingStyle.stroke..strokeWidth = 2.8..strokeCap = StrokeCap.round;
    canvas.drawPath(path, linePaint);
    final fillPath = Path.from(path);
    if (points.isNotEmpty) {
      fillPath.lineTo(points.last.dx, top + plotHeight);
      fillPath.lineTo(points.first.dx, top + plotHeight);
      fillPath.close();
      final fillPaint = Paint()..shader = LinearGradient(colors: [colors.primary.withValues(alpha: 0.18), colors.primary.withValues(alpha: 0.01)], begin: Alignment.topCenter, end: Alignment.bottomCenter).createShader(Rect.fromLTWH(left, top, plotWidth, plotHeight));
      canvas.drawPath(fillPath, fillPaint);
    }
    final dotPaint = Paint()..color = colors.primary;
    final haloPaint = Paint()..color = colors.surface;
    for (final point in points) {
      canvas.drawCircle(point, 5, haloPaint);
      canvas.drawCircle(point, 3.2, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant SavingsChartPainter oldDelegate) => oldDelegate.values != values || oldDelegate.colors != colors || oldDelegate.textColor != textColor || oldDelegate.languageCode != languageCode || oldDelegate.isRtl != isRtl;
}

class BudgetBarChartPainter extends CustomPainter {
  BudgetBarChartPainter({required this.income, required this.expenses, required this.savings, required this.textColor, required this.gridColor, required this.languageCode, required this.isRtl});
  final List<double> income;
  final List<double> expenses;
  final List<double> savings;
  final Color textColor;
  final Color gridColor;
  final String languageCode;
  final bool isRtl;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 58.0;
    const right = 12.0;
    const top = 14.0;
    const bottom = 34.0;
    final plotWidth = size.width - left - right;
    final plotHeight = size.height - top - bottom;
    final all = [...income, ...expenses, ...savings];
    final observedMin = all.reduce((a, b) => a < b ? a : b);
    final observedMax = all.reduce((a, b) => a > b ? a : b);
    final minValue = observedMin < 0 ? observedMin : 0.0;
    final maxValue = observedMax > 1 ? observedMax : 1.0;
    final low = minValue < 0 ? minValue * 1.12 : 0.0;
    final high = maxValue * 1.12;
    final span = (high - low).abs() < 0.001 ? 1.0 : high - low;
    double yFor(double value) => top + (high - value) / span * plotHeight;
    final gridPaint = Paint()..color = gridColor.withValues(alpha: 0.8)..strokeWidth = 1;
    final labelStyle = TextStyle(fontSize: 10, color: textColor);
    for (var i = 0; i <= 4; i++) {
      final value = high - span * i / 4;
      final y = yFor(value);
      canvas.drawLine(Offset(left, y), Offset(size.width - right, y), gridPaint);
      _drawText(canvas, _compactValue(value), Offset(2, y - 6), labelStyle);
    }
    final zeroY = yFor(0);
    canvas.drawLine(Offset(left, zeroY), Offset(size.width - right, zeroY), Paint()..color = textColor.withValues(alpha: 0.4)..strokeWidth = 1.3);
    final groupWidth = plotWidth / 12;
    final barWidth = groupWidth * 0.19 < 11.0 ? groupWidth * 0.19 : 11.0;
    final colors = [const Color(0xFF668F7C), const Color(0xFFC17A6E), const Color(0xFFB8915D)];
    for (var month = 0; month < 12; month++) {
      final visualMonth = isRtl ? 11 - month : month;
      final center = left + groupWidth * (visualMonth + 0.5);
      final values = [income[month], expenses[month], savings[month]];
      for (var series = 0; series < 3; series++) {
        final value = values[series];
        final x = center + (series - 1) * (barWidth + 2) - barWidth / 2;
        final y = yFor(value);
        final rect = Rect.fromLTRB(x, y < zeroY ? y : zeroY, x + barWidth, y > zeroY ? y : zeroY);
        canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(3)), Paint()..color = colors[series]);
      }
      _drawText(canvas, shortMonthFor(month + 1, languageCode), Offset(center - 12, size.height - 20), labelStyle, direction: isRtl ? TextDirection.rtl : TextDirection.ltr);
    }
  }

  String _compactValue(double value) {
    final absolute = value.abs();
    final sign = value < 0 ? '−' : '';
    if (absolute >= 1000000) return localizeDigits('$sign${(absolute / 1000000).toStringAsFixed(1)}m', languageCode);
    if (absolute >= 1000) return localizeDigits('$sign${(absolute / 1000).toStringAsFixed(1)}k', languageCode);
    return localizeDigits('$sign${absolute.toStringAsFixed(0)}', languageCode);
  }

  @override
  bool shouldRepaint(covariant BudgetBarChartPainter oldDelegate) => oldDelegate.income != income || oldDelegate.expenses != expenses || oldDelegate.savings != savings || oldDelegate.textColor != textColor || oldDelegate.gridColor != gridColor || oldDelegate.languageCode != languageCode || oldDelegate.isRtl != isRtl;
}

// -----------------------------------------------------------------------------
// Settings
// -----------------------------------------------------------------------------

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.store});
  final BudgetStore store;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _currencyController;

  @override
  void initState() {
    super.initState();
    _currencyController = TextEditingController(text: widget.store.currencyLabel);
  }

  @override
  void dispose() {
    _currencyController.dispose();
    super.dispose();
  }

  Future<void> _resetData() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr(context, 'Delete all budget data?')) ,
        content: Text(tr(context, 'This removes every transaction stored by Buxel on this device. This cannot be undone.')) ,
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr(context, 'Cancel'))),
          FilledButton.tonal(onPressed: () => Navigator.pop(context, true), child: Text(tr(context, 'Delete all data'))),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.store.clearAllTransactions();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(context, 'All transactions deleted.'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      key: const PageStorageKey('settings-scroll'),
      padding: const EdgeInsets.fromLTRB(22, 24, 22, 34),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PageHeading(title: tr(context, 'Settings'), subtitle: tr(context, 'Make Buxel feel right for you.')) ,
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr(context, 'Language'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(tr(context, 'Choose the language used throughout Buxel. The change is applied immediately.'), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                const SizedBox(height: 14),
                InputDecorator(
                  decoration: InputDecoration(border: OutlineInputBorder(borderRadius: BorderRadius.circular(14))),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: widget.store.languageCode,
                      items: const [
                        DropdownMenuItem(value: 'en', child: Text('English')),
                        DropdownMenuItem(value: 'fa', child: Text('فارسی')),
                      ],
                      onChanged: (value) {
                        if (value != null) widget.store.setLanguageCode(value);
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr(context, 'Currency display'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(tr(context, 'Choose the symbol or code shown beside amounts. Buxel does not convert currencies.'), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                const SizedBox(height: 14),
                TextField(controller: _currencyController, textCapitalization: TextCapitalization.characters, decoration: InputDecoration(labelText: tr(context, 'Currency symbol or code'), hintText: tr(context, 'e.g. €, USD, تومان'))),
                const SizedBox(height: 10),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: FilledButton.tonal(onPressed: () {
                    widget.store.setCurrencyLabel(_currencyController.text);
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(context, 'Currency display updated.'))));
                  }, child: Text(tr(context, 'Save currency'))) ,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr(context, 'Appearance'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(tr(context, 'Use the theme that is most comfortable on your screen.'), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<ThemeMode>(
                    segments: [
                      ButtonSegment(value: ThemeMode.system, label: Text(tr(context, 'System')), icon: const Icon(Icons.settings_suggest_outlined)),
                      ButtonSegment(value: ThemeMode.light, label: Text(tr(context, 'Light')), icon: const Icon(Icons.light_mode_outlined)),
                      ButtonSegment(value: ThemeMode.dark, label: Text(tr(context, 'Dark')), icon: const Icon(Icons.dark_mode_outlined)),
                    ],
                    selected: {widget.store.themeMode},
                    onSelectionChanged: (value) => widget.store.setThemeMode(value.first),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr(context, 'Data & privacy'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                const _InfoLine(icon: Icons.phone_android_outlined, text: 'Transactions are stored locally on this device. Buxel does not require an account; this version does not encrypt the local preference store.'),
                const SizedBox(height: 9),
                const _InfoLine(icon: Icons.cloud_off_outlined, text: 'There is no cloud sync or automatic backup in this version.'),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: _resetData,
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: Text(tr(context, 'Delete all transactions')),
                  style: OutlinedButton.styleFrom(foregroundColor: colors.error, side: BorderSide(color: colors.error.withValues(alpha: 0.45))),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          Center(
            child: Column(
              children: [
                Text('Buxel', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 0.5)),
                const SizedBox(height: 3),
                Text(tr(context, 'Version 1.2.0 · Budget Planner'), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 19, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(child: Text(tr(context, text), style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant))),
        ],
      );
}
