/// Ramadan price season: from 25 Sha'ban to the last day of Ramadan
/// (Umm al-Qura calendar). Offices raise prices in this period, so the
/// booking screen warns Saudi customers who pick a date inside it.
///
/// Dates computed 2026-12-01 from the Umm al-Qura calendar. Add the next
/// years' ranges here before 1451 AH.
class RamadanSeason {
  RamadanSeason._();

  static final List<(DateTime, DateTime)> _ranges = [
    (DateTime(2027, 2, 2), DateTime(2027, 3, 8)), // 1448
    (DateTime(2028, 1, 22), DateTime(2028, 2, 25)), // 1449
    (DateTime(2029, 1, 10), DateTime(2029, 2, 13)), // 1450
  ];

  /// True when [date] (day precision) falls inside a season range.
  static bool contains(DateTime date) {
    final d = DateTime(date.year, date.month, date.day);
    return _ranges.any((r) => !d.isBefore(r.$1) && !d.isAfter(r.$2));
  }
}
