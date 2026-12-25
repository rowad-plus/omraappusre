// Real run against the local copy of the site (never the live one):
// flutter test test/seats_beds_test.dart --dart-define=API_BASE=http://127.0.0.1:8766/api/v1/front --dart-define=TOKENS=<json file> --dart-define=SHOTS=<folder>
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
import 'package:rihlaty_mobile/models/trip.dart';
import 'package:rihlaty_mobile/screens/booking/booking_sheet.dart';
import 'package:rihlaty_mobile/screens/transport/transport_screen.dart';
import 'package:rihlaty_mobile/screens/trip_detail/trip_detail_screen.dart';
import 'package:rihlaty_mobile/state/app_state.dart';
import 'package:rihlaty_mobile/state/country_state.dart';
import 'package:rihlaty_mobile/widgets/bed_type_picker.dart';
import 'package:rihlaty_mobile/widgets/trip_card_gold.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tokens = String.fromEnvironment('TOKENS'), _shots = String.fromEnvironment('SHOTS'), _base = String.fromEnvironment('API_BASE');

ApiTrip _json(Map<String, dynamic> extra) => ApiTrip.fromJson({
      'id': 1, 'title': 'عمرة', 'price': 54000, 'currency': 'EGP', 'company': {'id': 2, 'name': 'شركة'}, ...extra,
    });

void main() {
  test('one card per room type, price per person; own type not repeated', () {
    final beds = [
      {'beds': 6, 'price': 54000, 'label': 'سعر الفرد في غرفة مشتركة 6 أسرّة'},
      {'beds': 5, 'price': 56000, 'label': 'سعر الفرد في غرفة مشتركة 5 أسرّة'},
      {'beds': 2, 'price': 75500, 'label': 'سعر الفرد في غرفة سريرين'},
    ];
    final cards = expandRoomCards([_json({'bed_options': beds, 'bed_base': 6}).toTrip()]);
    expect(cards.map((c) => c.beds), [6, 5, 2]);
    expect(cards.map((c) => c.price), ['54,000 ${cards[0].price.split(' ').skip(1).join(' ')}', startsWith('56,000'), startsWith('75,500')]);
    expect(cards[2].bedLabel, 'سعر الفرد في غرفة سريرين');
    // a server that does not name the own type yet: the shared room comes first
    expect(_json({'bed_options': beds}).toTrip().beds, 6);
  });
  test('trips without room types or bus times stay as they were', () {
    final t = _json({'room_options': [{'persons': 2, 'price': 500}]}).toTrip();
    expect((t.beds, t.bedLabel, t.legPart, t.bedOptions.isEmpty), (null, null, null, true));
    expect(expandRoomCards([t]).map((c) => c.roomPersons), [null, 2]);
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

  testWidgets('evening round-trip seat: listed, return bus required, booked', (t) async {
    final s = await state(t);
    for (final leg in ['go', 'return', 'round']) {
      final l = (await trips(t, s, leg: leg)).where((x) => x.id == 3221).toList();
      expect(l.map((x) => x.legPart).toSet(), {'am', 'pm'}, reason: leg);
    }
    final pm = (await trips(t, s, leg: 'round')).firstWhere((x) => x.id == 3221 && x.legPart == 'pm').toTrip();
    expect(pm.departureTimes, ['20:00']);
    await show(t, s, BookingSheet(trip: pm));
    await wait(t, () => has('موعد العودة من مكة').evaluate().isNotEmpty);
    expect(has('غرفة خاصة'), findsNothing);
    expect(has('اختر تاريخ الذهاب أولًا'), findsOneWidget);
    // choose the first departure day through the calendar's own result
    final detail = (await t.runAsync(() => s.fetchTripDetail(3221, leg: 'round', part: 'pm')))!;
    await show(t, s, BookingSheet(trip: pm, initialDate: detail.dates!.first.departureDate));
    await wait(t, () => find.byType(DropdownButtonFormField<String>).evaluate().isNotEmpty);
    await t.enterText(find.byType(TextField).at(0), 'محمد أحمد');
    await t.enterText(find.byType(TextField).at(1), '0500000000');
    await t.pump();
    await t.ensureVisible(find.byType(DropdownButtonFormField<String>));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byType(ElevatedButton).last);
    await t.pump(const Duration(milliseconds: 300));
    expect(has('اختر موعد العودة من مكة'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    await t.tap(find.byType(DropdownButtonFormField<String>));
    await t.pump(const Duration(milliseconds: 500));
    await shot(t, 'seat-return-list');
    await t.tap(has('9:00 م').last);
    await t.pump(const Duration(milliseconds: 500));
    await shot(t, 'seat-booking');
    await t.tap(find.byType(ElevatedButton).last);
    await wait(t, () => has('اختر وسيلة الدفع').evaluate().isNotEmpty); // booked, the payment choice opens
    await end(t);
  }, skip: skip);

  testWidgets('transport page: day and evening tickets', (t) async {
    final s = await state(t);
    await show(t, s, const TransportScreen());
    await wait(t, () => has('لا توجد رحلات نقل').evaluate().isNotEmpty || has('سعر المقعد').evaluate().isNotEmpty || has('ذهاب وعودة للفرد').evaluate().isNotEmpty);
    await shot(t, 'transport');
    for (var i = 0; i < 80 && has('8:00 م').evaluate().isEmpty; i++) {
      await t.drag(find.byType(RefreshIndicator), const Offset(0, -500));
      await t.pump(const Duration(milliseconds: 200));
    }
    await t.ensureVisible(has('8:00 م').first);
    await t.pump(const Duration(milliseconds: 300));
    expect(has('8:00 م'), findsWidgets);
    await shot(t, 'transport-evening');
    await end(t);
  }, skip: skip);

  testWidgets('Egypt: card per room type, trip page and booking by type', (t) async {
    final s = await state(t, size: const Size(320, 700), code: 'EG');
    final all = await trips(t, s, code: 'EG');
    final trip = all.firstWhere((x) => x.bedOptions.length > 1);
    final cards = expandRoomCards([trip.toTrip()]);
    expect(cards.length, trip.bedOptions.length);
    await show(t, s, Scaffold(body: ListView(padding: const EdgeInsets.all(12), children: [for (final c in cards) TripCardGold(trip: c, onTap: () {}, onBook: () {})])));
    await shot(t, 'eg-cards');
    await show(t, s, TripDetailScreen(trip: cards.last));
    await wait(t, () => find.byType(BedTypePicker).evaluate().isNotEmpty);
    await t.pump(const Duration(seconds: 1));
    await t.ensureVisible(find.byType(BedTypePicker));
    await shot(t, 'eg-detail');
    await show(t, s, BookingSheet(trip: cards.last));
    await wait(t, () => has('نوع الغرفة').evaluate().isNotEmpty && find.byType(CircularProgressIndicator).evaluate().isEmpty);
    final amount = cards.last.price.split(' ').first;
    expect(has(amount), findsWidgets);
    expect(has('غرفة خاصة (عائلي)'), findsNothing);
    await shot(t, 'eg-booking');
    await t.ensureVisible(find.text(cards.first.bedLabel!).last);
    await t.tap(find.text(cards.first.bedLabel!).last);
    await t.pump(const Duration(milliseconds: 300));
    expect(has(cards.first.price.split(' ').first), findsWidgets);
    final err = await t.runAsync(() async {
      final d = await s.fetchTripDetail(trip.id);
      return s.createBooking(tripId: trip.id, personsCount: 3, countryCode: 'EG', contactName: 'محمد أحمد', contactPhone: '01000000000', tripDateId: d!.dates!.first.id, beds: cards.last.beds);
    });
    expect(err!.error, null);
    await end(t);
  }, skip: skip);
}
