// Real run against the local copy of the site (never the live one):
// flutter test test/season_prices_test.dart --dart-define=API_BASE=http://127.0.0.1:8766/api/v1/front --dart-define=TOKENS=<json file> --dart-define=SHOTS=<folder>
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:rihlaty_mobile/models/api_trip.dart';
import 'package:rihlaty_mobile/models/country.dart';
import 'package:rihlaty_mobile/screens/booking/booking_sheet.dart';
import 'package:rihlaty_mobile/screens/trip_detail/trip_detail_screen.dart';
import 'package:rihlaty_mobile/state/app_state.dart';
import 'package:rihlaty_mobile/state/country_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tokens = String.fromEnvironment('TOKENS'), _shots = String.fromEnvironment('SHOTS'), _base = String.fromEnvironment('API_BASE');

void main() {
  test('the day decides the price; a shared day belongs to the later period', () {
    final t = ApiTrip.fromJson({
      'id': 1, 'title': 'عمرة', 'price': 120, 'currency': 'SAR', 'company': {'id': 2, 'name': 'شركة'},
      'season_prices': [
        {'from': '2027-02-04', 'to': '2027-02-17', 'label': 'أ', 'price': 170},
        {'from': '2027-02-17', 'to': '2027-02-27', 'label': 'ب', 'price': 480},
      ],
    });
    double on(int m, int d) => t.priceOn(DateTime(2027, m, d));
    expect([on(2, 3), on(2, 4), on(2, 16), on(2, 17), on(2, 27), on(2, 28)], [120, 170, 170, 480, 480, 120]);
    expect(t.toTrip().price, startsWith('120 '));
    expect(t.toTrip(day: DateTime(2027, 2, 10)).price, startsWith('170 '));
  });

  final skip = !_base.startsWith('http://127.0.0.1');

  Future<AppState> state(WidgetTester t, {Size size = const Size(390, 844), String code = 'SA'}) async {
    HttpOverrides.global = null;
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({'rihlaty_api_token': (jsonDecode(File(_tokens).readAsStringSync()) as Map)['pilgrim'] as String});
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (_) async => Directory.systemTemp.path);
    CountryState.selected.value = Country(
        code: code, nameKey: code == 'SA' ? 'country.saudi' : 'country.egypt', flagEmoji: '', currencyCode: code == 'SA' ? 'SAR' : 'EGP', hasContent: true);
    addTearDown(() => CountryState.selected.value = null);
    late AppState s;
    await t.runAsync(() async {
      await initializeDateFormatting('ar');
      final font = FontLoader('Plex');
      for (final f in ['Regular', 'Bold']) {
        font.addFont(Future.value(ByteData.sublistView(File('D:/umra/omra_admin-flutter/assets/fonts/IBMPlexSansArabic-$f.ttf').readAsBytesSync())));
      }
      await font.load();
      await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      s = AppState();
      await s.restoreSession();
    });
    expect(s.isLoggedIn, true);
    return s;
  }

  Future<void> wait(WidgetTester t, bool Function() ok) async {
    for (var i = 0; i < 250 && !ok(); i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(ok(), true, reason: 'timed out: ${t.widgetList<Text>(find.byType(Text)).map((x) => x.data ?? '').join(' | ')}');
  }

  Future<void> show(WidgetTester t, AppState s, Widget w) async {
    await t.pumpWidget(RepaintBoundary(
      key: const Key('shot'),
      child: ChangeNotifierProvider.value(
        value: s,
        child: MaterialApp(
          key: UniqueKey(),
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: ThemeData(useMaterial3: true, fontFamily: 'Plex'),
          home: w,
        ),
      ),
    ));
    await t.pump();
  }

  Future<void> shot(WidgetTester t, String name) async {
    await t.pump(const Duration(milliseconds: 400));
    final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
    await t.runAsync(() async {
      final img = await b.toImage(pixelRatio: 1.5);
      File('$_shots/$name.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
    });
  }

  Finder has(String s) => find.textContaining(s, findRichText: true);

  Future<List<ApiTrip>> trips(WidgetTester t, AppState s, {String? leg, String code = 'SA'}) async =>
      (await t.runAsync(() => s.fetchTrips(countryCode: code, leg: leg, companyId: code == 'SA' ? 8 : 2794)))!;

  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  }

  const ramadan = '2027-02-10', normal = '2027-01-20';
  Future<void> open(WidgetTester t, AppState s, ApiTrip x, String day, {int? room}) async {
    final c = x.toTrip();
    await show(t, s, BookingSheet(trip: room == null ? c : c.withRoom(c.roomOptions.firstWhere((r) => r.persons == room)), initialDate: day));
    await wait(t, () => has('الإجمالي').evaluate().isNotEmpty && find.byType(CircularProgressIndicator).evaluate().isEmpty);
    await t.pump(const Duration(milliseconds: 300));
  }

  /// A real departure day of the trip inside / outside the first period (4-16 Feb 2027).
  Future<String> dayOf(WidgetTester t, AppState s, ApiTrip x, bool inside, {String? leg}) async {
    final d = (await t.runAsync(() => s.fetchTripDetail(x.id, leg: leg, part: x.legPart)))!;
    return d.dates!.map((e) => e.departureDate).firstWhere((e) => inside == (e.compareTo('2027-02-04') >= 0 && e.compareTo('2027-02-16') <= 0));
  }

  testWidgets('shared: normal day, Ramadan day, booking', (t) async {
    final s = await state(t);
    final x = (await trips(t, s)).firstWhere((x) => x.id == 3230);
    await open(t, s, x, normal);
    expect(has('120'), findsWidgets);
    expect(has('سعر هذا اليوم في موسم رمضان'), findsNothing);
    await open(t, s, x, ramadan);
    expect(has('170'), findsWidgets);
    expect(has('سعر هذا اليوم في موسم رمضان'), findsOneWidget);
    await shot(t, 'season-shared');
    await t.enterText(find.byType(TextField).at(0), 'محمد أحمد');
    await t.enterText(find.byType(TextField).at(1), '0500000000');
    await t.pump();
    await t.tap(find.byType(ElevatedButton).last);
    await wait(t, () => has('اختر وسيلة الدفع').evaluate().isNotEmpty); // booked
    await shot(t, 'season-pay');
    await end(t);
  }, skip: skip);

  testWidgets('private room for two: the server total of that day', (t) async {
    final s = await state(t);
    final x = (await trips(t, s)).firstWhere((x) => x.roomOptions.containsKey(2) && x.id != 3104);
    for (final inside in [false, true]) {
      final d = await dayOf(t, s, x, inside);
      final q = (await t.runAsync(() => s.getBookingQuote(tripId: x.id, personsCount: 2, countryCode: 'SA', privateRoom: true, date: d)))!;
      debugPrint('trip ${x.id} $d private for two = ${q.totalPrice}');
      await open(t, s, x, d, room: 2);
      expect(has(q.totalPrice.toStringAsFixed(0)), findsWidgets, reason: d);
    }
    await shot(t, 'season-private');
    await end(t);
  }, skip: skip);

  testWidgets('seat only and the trip page', (t) async {
    final s = await state(t);
    for (final leg in ['go', 'return', 'round']) {
      final x = (await trips(t, s, leg: leg)).firstWhere((x) => x.seasonPrices.isNotEmpty);
      final p = x.priceOn(DateTime(2027, 2, 10));
      debugPrint('trip ${x.id} $leg ${x.price} -> $p');
      expect(p, isNot(x.price));
      await open(t, s, x, await dayOf(t, s, x, true, leg: leg));
      expect(has(p.toStringAsFixed(0)), findsWidgets, reason: leg);
    }
    await shot(t, 'season-seat');
    final x = (await trips(t, s)).firstWhere((x) => x.id == 3230);
    await show(t, s, TripDetailScreen(trip: x.toTrip()));
    await wait(t, () => has('أسعار موسم رمضان').evaluate().isNotEmpty);
    await t.ensureVisible(has('أسعار موسم رمضان'));
    await shot(t, 'season-detail');
    await end(t);
  }, skip: skip);
}
