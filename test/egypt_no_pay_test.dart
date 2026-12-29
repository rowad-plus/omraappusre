import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:rihlaty_mobile/data/country_catalog.dart';
import 'package:rihlaty_mobile/models/api_tracking.dart';
import 'package:rihlaty_mobile/models/api_trip.dart';
import 'package:rihlaty_mobile/screens/booking/booking_sheet.dart';
import 'package:rihlaty_mobile/screens/booking/trip_tracking_screen.dart';
import 'package:rihlaty_mobile/l10n/translations.dart';
import 'package:rihlaty_mobile/services/assistant_service.dart';
import 'package:rihlaty_mobile/state/app_state.dart';
import 'package:rihlaty_mobile/state/country_state.dart';
import 'package:rihlaty_mobile/state/locale_state.dart';
import 'package:rihlaty_mobile/widgets/bottom_nav_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

ApiTrip _trip(bool eg) => ApiTrip.fromJson({
      'id': 9, 'title': 'رحلة', 'price': eg ? 54000 : 300, 'currency': eg ? 'EGP' : 'SAR', 'type': 'economy',
      'duration_days': 15, 'online_payment': !eg, 'whatsapp_booking': eg, 'company': {'id': 2, 'name': 'مكتب'},
    });

class _State extends AppState {
  _State(this.eg);
  final bool eg;
  bool cancelled = false;
  @override
  Future<ApiTrip?> fetchTripDetail(int id, {String? leg, String? part}) async => _trip(eg);
  @override
  Future<ApiTracking?> fetchTracking(int id) async => ApiTracking.fromJson({
        'booking_id': id, 'ref': 'BK-1', 'status': cancelled ? 'cancelled' : 'pending', 'can_cancel': !cancelled,
        'headline': 'h', 'stages': [], 'labels': <String, dynamic>{'people_title': 'x'},
      });
  @override
  Future<List<Map<String, dynamic>>> fetchContactChecks() async => [];
  @override
  Future<List<Map<String, dynamic>>> fetchOfficeChecks() async => [];
  @override
  Future<String?> cancelBooking(int id) async {
    cancelled = true;
    return null;
  }
}

Future<void> _show(WidgetTester t, AppState s, Widget w) async {
  t.view.physicalSize = const Size(780, 5000);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'), (_) async => '.');
  await initializeDateFormatting('ar');
  await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: s, child: MaterialApp(home: Directionality(textDirection: TextDirection.rtl, child: w))));
  await _settle(t);
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  testWidgets('Egypt: a booking request, no payment anywhere', (t) async {
    await _show(t, _State(true), BookingSheet(trip: _trip(true).toTrip()));
    expect(find.text('إرسال طلب الحجز'), findsOneWidget);
    expect(find.text('احجز وادفع الآن'), findsNothing);
    expect(find.textContaining('ادفع الآن'), findsNothing);
    expect(find.textContaining('لا يوجد دفع الآن'), findsOneWidget);
    expect(find.textContaining('بعد الدفع'), findsNothing);
  });
  testWidgets('Saudi: payment stays as it was', (t) async {
    await _show(t, _State(false), BookingSheet(trip: _trip(false).toTrip()));
    expect(find.text('احجز وادفع الآن'), findsOneWidget);
    expect(find.text('إرسال طلب الحجز'), findsNothing);
    expect(find.textContaining('بعد الدفع'), findsOneWidget);
  });
  testWidgets('tracking: «إلغاء الحجز» asks, cancels, then goes away', (t) async {
    final s = _State(true);
    await _show(t, s, const TripTrackingScreen(bookingId: 1));
    await t.tap(find.text('إلغاء الحجز'));
    await _settle(t);
    expect(s.cancelled, isFalse);
    await t.tap(find.text('نعم، إلغاء'));
    await _settle(t);
    expect(s.cancelled, isTrue);
    expect(find.text('إلغاء الحجز'), findsNothing);
    await t.pump(const Duration(seconds: 6));
  });
  test('third tab: transport in Saudi Arabia only, not in Egypt', () {
    addTearDown(() => CountryState.selected.value = null);
    CountryState.selected.value = CountryCatalog.byCode('SA');
    expect(AppBottomNavBar.items.map((e) => e.label), contains('نقل فقط'));
    CountryState.selected.value = CountryCatalog.byCode('EG');
    expect(AppBottomNavBar.items.map((e) => e.label), isNot(contains('نقل فقط')));
    expect(AppBottomNavBar.items.length, 4);
  });
  test('«رفيق» in every language; in Egypt the third tab is the design request', () {
    addTearDown(() {
      AssistantService.start.value = null;
      CountryState.selected.value = null;
      LocaleState.locale.value = const Locale('ar');
    });
    AssistantService.start.value = const AssistantStart('', '', '', []);
    CountryState.selected.value = CountryCatalog.byCode('EG');
    expect(AppBottomNavBar.items.map((e) => e.label).toList().sublist(1, 3), ['رفيق', tr('nav.design')]);
    LocaleState.locale.value = const Locale('en');
    expect(AppBottomNavBar.items[1].label, 'Rafiq');
  });
}
