/// Bus departure / return-from-Makkah times on trip cards and the trip page.
class BusTimes {
  /// The times the office really set: «00:00» is the empty value of the office form.
  static List<String> real(Iterable<String> times) => times
      .where((t) => RegExp(r'^\d{1,2}:\d{2}').hasMatch(t) && !t.startsWith('00:00'))
      .toSet()
      .toList();

  /// «13:00» → «1:00 م» / «1:00 PM»; up to three times.
  static String label(List<String> times, {required bool ar}) => times.take(3).map((hm) {
        final p = hm.split(':');
        final h = int.tryParse(p.first) ?? 0;
        final h12 = h % 12 == 0 ? 12 : h % 12;
        final m = p[1].padLeft(2, '0').substring(0, 2);
        return '$h12:$m ${ar ? (h >= 12 ? 'م' : 'ص') : (h >= 12 ? 'PM' : 'AM')}';
      }).join(ar ? '، ' : ', ');
}
