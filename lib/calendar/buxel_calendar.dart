import 'package:shamsi_date/shamsi_date.dart';

/// Calendar helpers for Buxel.
///
/// Transactions continue to be persisted as Gregorian [DateTime] values. The
/// active language controls how dates are presented and how months/years are
/// grouped in the UI.
class BuxelCalendar {
  const BuxelCalendar._();

  static bool usesJalali(String languageCode) =>
      languageCode.toLowerCase().startsWith('fa');

  static ({int year, int month}) partsFor(
    DateTime date,
    String languageCode,
  ) {
    if (usesJalali(languageCode)) {
      final jalali = Jalali.fromDateTime(date);
      return (year: jalali.year, month: jalali.month);
    }
    return (year: date.year, month: date.month);
  }

  /// Returns a Gregorian DateTime at the middle of the selected calendar month.
  /// This is used to preserve the closest equivalent period when the user
  /// switches between Gregorian and Jalali calendar modes.
  static DateTime middleOfPeriod(
    int year,
    int month,
    String languageCode,
  ) {
    if (usesJalali(languageCode)) {
      return Jalali(year, month, 15).toDateTime();
    }
    return DateTime(year, month, 15);
  }

  /// Converts a selected calendar month to its Gregorian start date.
  static DateTime periodStart(
    int year,
    int month, {
    required bool jalali,
  }) {
    if (jalali) return Jalali(year, month, 1).toDateTime();
    return DateTime(year, month, 1);
  }

  static int yearOf(DateTime date, {required bool jalali}) =>
      jalali ? Jalali.fromDateTime(date).year : date.year;

  static int monthOf(DateTime date, {required bool jalali}) =>
      jalali ? Jalali.fromDateTime(date).month : date.month;
}
