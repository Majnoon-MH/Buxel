import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:buxel/main.dart';
import 'package:buxel/calendar/buxel_calendar.dart';
import 'package:buxel/l10n/app_strings.dart';

void main() {
  group('Budget calculations', () {
    test('savings equals income minus expenses', () {
      final store = BudgetStore();
      store.addTransaction(BudgetTransaction(
        id: 'income-1',
        date: DateTime(2026, 1, 5),
        category: 'Salary',
        description: '',
        amount: 2500,
        type: TransactionType.income,
      ));
      store.addTransaction(BudgetTransaction(
        id: 'expense-1',
        date: DateTime(2026, 1, 8),
        category: 'Rent',
        description: '',
        amount: 800,
        type: TransactionType.expense,
      ));

      final totals = store.totalsForMonth(2026, 1);
      expect(totals.income, 2500);
      expect(totals.expenses, 800);
      expect(totals.savings, 1700);
      expect(totals.savingsPercent, closeTo(68, 0.0001));
    });

    test('savings percentage is zero when income is zero', () {
      const totals = MonthlyTotals(income: 0, expenses: 125);
      expect(totals.savings, -125);
      expect(totals.savingsPercent, 0);
    });

    test('transactions are grouped by their calendar month', () {
      final store = BudgetStore();
      store.addTransaction(BudgetTransaction(
        id: 'jan',
        date: DateTime(2026, 1, 31),
        category: 'Groceries',
        description: '',
        amount: 40,
        type: TransactionType.expense,
      ));
      store.addTransaction(BudgetTransaction(
        id: 'feb',
        date: DateTime(2026, 2, 1),
        category: 'Transport',
        description: '',
        amount: 20,
        type: TransactionType.expense,
      ));

      expect(store.transactionsForMonth(2026, 1), hasLength(1));
      expect(store.transactionsForMonth(2026, 2), hasLength(1));
      expect(store.totalsForMonth(2026, 1).expenses, 40);
      expect(store.totalsForMonth(2026, 2).expenses, 20);
    });
  });

  group('Persian localization', () {
    test('translates the primary navigation and settings labels', () {
      expect(translateText('fa', 'Overview'), 'نمای کلی');
      expect(translateText('fa', 'Transactions'), 'تراکنش‌ها');
      expect(translateText('fa', 'Language'), 'زبان');
    });

    test('uses Persian month names and localized digits', () {
      expect(monthNamesFor('fa').first, 'فروردین');
      expect(localizeDigits('2026', 'fa'), '۲۰۲۶');
      expect(localizeDigits('2026', 'en'), '2026');
      expect(formatNumber(1234.5, languageCode: 'fa'), '۱٬۲۳۴٫۵');
      expect(formatPercent(65.5, languageCode: 'fa'), '۶۵٫۵٪');
    });

    test('normalizes Persian and Arabic-Indic amount input', () {
      expect(normalizeDigits('۱۲۳٫۴۵'), '123.45');
      expect(normalizeDigits('١٢٣٫٤٥'), '123.45');
    });

    test('converts Gregorian dates to accurate Jalali calendar parts', () {
      final nowruz = BuxelCalendar.partsFor(DateTime(2025, 3, 21), 'fa');
      final lastDayOfYear = BuxelCalendar.partsFor(DateTime(2025, 3, 20), 'fa');
      expect(nowruz, (year: 1404, month: 1));
      expect(lastDayOfYear, (year: 1403, month: 12));
      expect(BuxelCalendar.partsFor(DateTime(2025, 3, 21), 'en'),
          (year: 2025, month: 3));
    });

    test('formats transaction dates with Jalali month and year', () {
      expect(formatDate(DateTime(2025, 3, 21), 'fa'), '۱ فروردین ۱۴۰۴');
      expect(formatDate(DateTime(2025, 3, 21), 'en'), '21 Mar 2025');
    });

    test('groups transactions by Jalali month and year boundaries', () {
      final store = BudgetStore();
      store.addTransaction(BudgetTransaction(
        id: 'esfand',
        date: DateTime(2025, 3, 20),
        category: 'Before Nowruz',
        description: '',
        amount: 40,
        type: TransactionType.expense,
      ));
      store.addTransaction(BudgetTransaction(
        id: 'farvardin',
        date: DateTime(2025, 3, 21),
        category: 'After Nowruz',
        description: '',
        amount: 20,
        type: TransactionType.expense,
      ));

      expect(store.totalsForMonth(1403, 12, jalali: true).expenses, 40);
      expect(store.totalsForMonth(1404, 1, jalali: true).expenses, 20);
      expect(store.transactionsForYear(1403, jalali: true).single.id, 'esfand');
      expect(store.totalsForYear(1404, jalali: true).first.expenses, 20);
    });

    test('calendar period can be translated across language modes', () {
      final gregorianJanuary = BuxelCalendar.middleOfPeriod(2025, 1, 'en');
      final jalaliParts = BuxelCalendar.partsFor(gregorianJanuary, 'fa');
      expect(jalaliParts.year, 1403);
      expect(jalaliParts.month, 10);
      final jalaliStart = BuxelCalendar.periodStart(1404, 1, jalali: true);
      expect(jalaliStart, DateTime(2025, 3, 21));
    });

    test('language selection updates the app preference state', () {
      final store = BudgetStore();
      expect(store.languageCode, 'en');
      store.setLanguageCode('fa');
      expect(store.languageCode, 'fa');
      store.setLanguageCode('unsupported');
      expect(store.languageCode, 'en');
    });

    testWidgets('Persian locale uses right-to-left text direction', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('fa'),
          supportedLocales: const [Locale('en'), Locale('fa')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Builder(
            builder: (context) => Text(Directionality.of(context).name),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('rtl'), findsOneWidget);
    });
  });

}
