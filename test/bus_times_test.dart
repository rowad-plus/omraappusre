import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rihlaty_mobile/core/bus_times.dart';
import 'package:rihlaty_mobile/models/api_trip.dart';
import 'package:rihlaty_mobile/state/locale_state.dart';
import 'package:rihlaty_mobile/widgets/trip_card_gold.dart';

ApiTrip trip(Map<String, dynamic> x) => ApiTrip.fromJson({
      'id': 1, 'title': 'رحلة', 'type': 'economy', 'price': 150, 'currency': 'ريال',
      'duration_days': 3, 'schedule_type': 'daily',
      'company': {'id': 2, 'name': 'مكتب'}, 'departure_city': {'id': 29, 'name': 'الرياض'}, ...x
    });

void main() {
  test('00:00 is not a time; labels read like the website', () {
    expect(BusTimes.real(['00:00', '13:00', '', 'x', '13:00']), ['13:00']);
    expect(BusTimes.label(['13:00', '00:30', '12:05'], ar: true), '1:00 م، 12:30 ص، 12:05 م');
    expect(BusTimes.label(['05:00'], ar: false), '5:00 AM');
  });
  test('times reach the card model, also on the private-room card', () {
    final t = trip({'departure_times': ['13:00'], 'return_times': ['05:00'], 'room_options': [{'persons': 2, 'price': 350}]}).toTrip();
    expect([t.departureTimes, t.returnTimes], [['13:00'], ['05:00']]);
    expect(t.roomOptions, hasLength(1));
    for (final r in t.roomOptions) { expect(t.withRoom(r).departureTimes, ['13:00']); }
    expect(trip({'departure_times': [], 'day_departure_times': {'4': ['15:30']}}).toTrip().departureTimes, ['15:30']);
    expect(trip({'departure_times': ['00:00'], 'return_times': ['00:00']}).toTrip().departureTimes, isEmpty);
  });
  for (final w in [320.0, 390.0]) {
    testWidgets('card shows both times at $w', (tester) async {
      tester.view.physicalSize = Size(w, 900); tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      LocaleState.locale.value = const Locale('ar');
      Future<void> show(ApiTrip t) => tester.pumpWidget(MaterialApp(home: Directionality(textDirection: TextDirection.rtl,
          child: Scaffold(body: SingleChildScrollView(child: TripCardGold(trip: t.toTrip()))))));
      await show(trip({'departure_times': ['13:00'], 'return_times': ['05:00']}));
      expect(find.text('الانطلاق 1:00 م'), findsOneWidget);
      expect(find.text('العودة من مكة 5:00 ص'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await show(trip({'departure_times': ['00:00']}));
      expect(find.textContaining('الانطلاق'), findsNothing);
    });
  }
}
