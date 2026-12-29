import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:rihlaty_mobile/models/api_trip.dart';
import 'package:rihlaty_mobile/screens/booking/booking_sheet.dart';
import 'package:rihlaty_mobile/screens/transport/transport_screen.dart';
import 'package:rihlaty_mobile/screens/trip_detail/trip_detail_screen.dart';
import 'package:rihlaty_mobile/state/app_state.dart';
import 'package:rihlaty_mobile/widgets/bed_type_picker.dart';
import 'package:rihlaty_mobile/widgets/trip_media_grid.dart';
import 'package:shared_preferences/shared_preferences.dart';

ApiTrip _seat(String? leg) => ApiTrip.fromJson({
      'id': 7, 'title': 'عمرة', 'price': 85, 'currency': 'ريال سعودي', 'type': 'economy',
      'schedule_type': 'daily', 'duration_days': 3, 'one_way_leg': leg, 'one_way_from': 'الرياض', 'one_way_to': 'مكة',
      'departure_times': ['12:00'], 'return_times': ['15:00'],
      'hotel_name': 'فندق', 'images': ['https://example.test/room.jpg'],
      'company': {'id': 2, 'name': 'قافلة اليقين'},
    });

class _State extends AppState {
  final plain = <bool>[];
  @override
  Future<List<ApiTrip>> fetchTrips(
      {String? countryCode, String? type, int? companyId, int? cityId, int? priorityCityId, String? leg, bool plainNames = false}) async {
    plain.add(plainNames);
    return [_seat(leg)];
  }

  @override
  Future<ApiTrip?> fetchTripDetail(int id, {String? leg, String? part}) async => _seat(leg);
}

void main() {
  testWidgets('a tap anywhere on a bus card opens the booking: no trip page, rooms or photos', (t) async {
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (_) async => '.');
    await initializeDateFormatting('ar');
    final s = _State();
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
        value: s,
        child: const MaterialApp(
            home: Directionality(textDirection: TextDirection.rtl, child: TransportScreen()))));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(s.plain, [true, true, true]);
    expect(find.text('نقل فقط · بدون فندق'), findsWidgets);
    await t.tap(find.text('قافلة اليقين').first);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.byType(BookingSheet), findsOneWidget);
    expect(find.byType(TripDetailScreen), findsNothing);
    expect(find.byType(BedTypePicker), findsNothing);
    expect(find.byType(TripMediaGrid), findsNothing);
    expect(find.byType(Checkbox), findsNothing); // the private-room tick
    expect(find.textContaining('غرف'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
