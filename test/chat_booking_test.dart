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
import 'package:rihlaty_mobile/screens/booking/booking_sheet.dart';
import 'package:rihlaty_mobile/state/app_state.dart';
import 'package:rihlaty_mobile/state/country_state.dart';
import 'package:rihlaty_mobile/widgets/whatsapp_chat.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tokens = String.fromEnvironment('TOKENS'), _shots = String.fromEnvironment('SHOTS'), _base = String.fromEnvironment('API_BASE');


void main() {
  final skip = !_base.startsWith('http://127.0.0.1');

  Future<AppState> state(WidgetTester t, {Size size = const Size(390, 844), String code = 'SA'}) async {
    HttpOverrides.global = null;
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({'rihlaty_api_token': (jsonDecode(File(_tokens).readAsStringSync()) as Map)['pilgrim'] as String});
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (_) async => Directory.systemTemp.path);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('com.llfbandit.record/messages'), (_) async => null);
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

  testWidgets('book by chat: the chat opens in the app, then «pay now» inside it', (t) async {
    final s = await state(t, size: const Size(390, 1700));
    final trip = (await trips(t, s)).firstWhere((x) => x.id == 3102);
    await show(t, s, BookingSheet(trip: trip.toTrip(), initialDate: DateTime.now().add(const Duration(days: 5)).toIso8601String().substring(0, 10)));
    await wait(t, () => has('احجز عبر الشات').evaluate().isNotEmpty);
    expect(has('احجز عبر واتساب'), findsNothing);
    await t.pump(const Duration(seconds: 1));
    final boxes = find.byType(EditableText);
    await t.enterText(boxes.at(0), 'احمد الاحمدي');
    await t.enterText(boxes.at(1), '500000000');
    await t.ensureVisible(find.text('احجز عبر الشات'));
    await shot(t, 'app1');
    await t.tap(find.text('احجز عبر الشات'));
    await wait(t, () => find.byType(WaChatScreen).evaluate().isNotEmpty && has('طلب حجز عبر الشات').evaluate().isNotEmpty);
    expect(has('لا تدفع شيئًا الآن'), findsOneWidget);
    expect(has('ريال الآن'), findsNothing);
    await shot(t, 'app2');
    // the office answers from its own app
    await t.runAsync(() async {
      final h = HttpClient();
      Future<dynamic> call(String m, String path, [Map? body]) async {
        final r = await h.openUrl(m, Uri.parse(_base.replaceFirst('/front', '/provider') + path));
        r.headers
          ..set('Authorization', 'Bearer ${(jsonDecode(File(_tokens).readAsStringSync()) as Map)['office']}')
          ..set('Accept', 'application/json')
          ..contentType = ContentType.json;
        if (body != null) r.add(utf8.encode(jsonEncode(body)));
        return jsonDecode(await utf8.decodeStream(await r.close()));
      }

      final id = ((await call('GET', '/chats'))['data'] as List).firstWhere((x) => x['tag'] == 'تأكيد التوافر')['booking_id'];
      await call('POST', '/bookings/$id/chat', {'type': 'text', 'body': 'متوفر'});
    });
    await wait(t, () => has('ريال الآن').evaluate().isNotEmpty);
    await shot(t, 'app3');
    await t.tap(has('ريال الآن'));
    await wait(t, () => has('مدى').evaluate().isNotEmpty || has('بطاقة').evaluate().isNotEmpty);
    await shot(t, 'app4');
    await end(t);
  }, skip: skip);

  testWidgets('an office without it keeps its own button', (t) async {
    final s = await state(t, size: const Size(390, 1700));
    final trip = (await t.runAsync(() => s.fetchTrips(countryCode: 'SA')))!.firstWhere((x) => x.companyId != 8);
    await show(t, s, BookingSheet(trip: trip.toTrip()));
    await wait(t, () => has('ادفع الآن').evaluate().isNotEmpty);
    await t.pump(const Duration(seconds: 1));
    expect(find.text('احجز عبر الشات'), findsNothing);
    await end(t);
  }, skip: skip);
}
