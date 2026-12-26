// Real run against the local copy of the site (never the live one):
// flutter test test/assistant_test.dart --dart-define=API_BASE=http://127.0.0.1:8766/api/v1/front --dart-define=TOKENS=<json file> --dart-define=SHOTS=<folder>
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
import 'package:rihlaty_mobile/models/country.dart';
import 'package:rihlaty_mobile/screens/assistant/assistant_screen.dart';
import 'package:rihlaty_mobile/screens/trip_detail/trip_detail_screen.dart';
import 'package:rihlaty_mobile/services/assistant_service.dart';
import 'package:rihlaty_mobile/state/app_state.dart';
import 'package:rihlaty_mobile/state/country_state.dart';
import 'package:rihlaty_mobile/widgets/trip_media_grid.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tokens = String.fromEnvironment('TOKENS'), _shots = String.fromEnvironment('SHOTS'), _base = String.fromEnvironment('API_BASE');


/// The local copy cannot send WhatsApp messages: the server makes the code, then says it was not sent.
class _LocalCodes extends AppState {
  @override
  Future<String?> sendRegisterOtp({required String name, String? email, required String phone}) async {
    final e = await super.sendRegisterOtp(name: name, email: email, phone: phone);
    return e != null && e.contains('إرسال رمز') ? null : e;
  }
}

Future<String> _codeOf(String phone) async {
  final r = await Process.run('C:/Program Files/MySQL/MySQL Server 8.4/bin/mysql.exe',
      ['-uroot', '-P3377', '-h127.0.0.1', 'omraway_local', '-N', '-e', "select code from phone_otps where phone='+966$phone'"]);
  return '${r.stdout}'.trim();
}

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

  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  }

  Future<void> say(WidgetTester t, String x) async {
    await t.enterText(find.byType(TextField).last, x);
    await t.testTextInput.receiveAction(TextInputAction.send);
    await t.pump();
    await wait(t, () => !AssistantService.current.items.last.containsKey('u'));
    await t.pump(const Duration(milliseconds: 400));
  }

  testWidgets('trip details open from a card, a seat and the confirm card', (t) async {
    final s = await state(t);
    AssistantService.current = AssistantChat();
    await t.runAsync(() => AssistantService.refresh(s));
    await show(t, s, const AssistantScreen());
    Future<void> look(String button, String shotName, {String? price}) async {
      if (button == 'التفاصيل') {
        // the card opens first, the full page from inside it
        await t.ensureVisible(find.text(button).first);
        await t.pump(const Duration(milliseconds: 300));
        await t.tap(find.text(button).first);
        await t.pump(const Duration(milliseconds: 300));
        button = 'البرنامج والصور كاملة';
      }
      await t.ensureVisible(find.text(button).first);
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.text(button).first);
      await wait(t, () => find.byType(TripDetailScreen).evaluate().isNotEmpty);
      await wait(t, () => has('تفاصيل الرحلة').evaluate().isNotEmpty);
      await t.pump(const Duration(seconds: 1));
      await shot(t, shotName);
      if (shotName.endsWith('seat')) {
        expect(has('بدون فندق'), findsWidgets);
        expect(has('برنامج'), findsNothing);
      }
      if (price != null) expect(find.descendant(of: find.byType(TripDetailScreen), matching: has(price)), findsWidgets);
      t.state<NavigatorState>(find.byType(Navigator).first).pop();
      await t.pump(const Duration(seconds: 1));
    }

    await say(t, 'باص ذهاب فقط بدون فندق من الرياض 11 فبراير 2027 من رواد بلس لشخص واحد');
    await look('التفاصيل', 'ai-details-seat', price: '${((AssistantService.current.items.firstWhere((i) => i['b'] is Map && i['b']['t'] == 'trips')['b'] as Map)['items'] as List).first['total']}');
    AssistantService.current = AssistantChat();
    await show(t, s, const AssistantScreen());
    await say(t, 'عمره من الرياض 3 ايام 10 فبراير 2027 لشخصين من رواد بلس غرفة خاصة');
    await shot(t, 'ai-private');
    await look('التفاصيل', 'ai-details-card', price: '${((AssistantService.current.items.firstWhere((i) => i['b'] is Map && i['b']['t'] == 'trips')['b'] as Map)['items'] as List).first['total']}');
    await say(t, 'احجز الاولى');
    await say(t, '1');
    await look('تفاصيل الرحلة', 'ai-details-book');
    await end(t);
  }, skip: skip);

  testWidgets('three short cards, two room buttons, more, and an office asked by part of its name', (t) async {
    final s = await state(t, size: const Size(390, 1150));
    AssistantService.current = AssistantChat();
    await t.runAsync(() => AssistantService.refresh(s));
    await show(t, s, const AssistantScreen());
    int cards() => (((AssistantService.current.items.lastWhere((i) => i['b'] is Map && i['b']['t'] == 'trips')['b'] as Map)['items']) as List).length;
    await say(t, 'عمرة من الرياض الخميس لشخصين');
    expect(cards(), 3);
    expect(find.text('غرفة خاصة'), findsOneWidget);
    await shot(t, 'easy-1');
    await t.tap(find.text('التفاصيل').first);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('البرنامج والصور كاملة'), findsOneWidget);
    await shot(t, 'easy-2');
    await t.tap(find.text('غرفة خاصة').first);
    await t.pump();
    await wait(t, () => !AssistantService.current.items.last.containsKey('u'));
    await t.pump(const Duration(milliseconds: 400));
    expect((AssistantService.current.state['room']), 'private');
    final more = has('المزيد (').last;
    await t.ensureVisible(more);
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(more);
    await t.pump();
    await wait(t, () => !AssistantService.current.items.last.containsKey('u'));
    await t.pump(const Duration(milliseconds: 400));
    expect(cards(), 6);
    AssistantService.current = AssistantChat();
    await show(t, s, const AssistantScreen());
    await say(t, 'عاوز رحلة تبع شركة اليقين');
    expect(find.text('قافلة اليقين 2'), findsOneWidget);
    await shot(t, 'easy-3');
    await end(t);
  }, skip: skip);

  testWidgets('photos of a trip open inside the chat', (t) async {
    final s = await state(t);
    AssistantService.current = AssistantChat();
    await t.runAsync(() => AssistantService.refresh(s));
    await show(t, s, const AssistantScreen());

    await say(t, 'عمرة من الرياض الخميس لشخصين غرفة مشتركة');
    await wait(t, () => has('الصور ').evaluate().isNotEmpty);
    await say(t, 'الرحلة الاولى عاوز اشوف الصور بتاعتها');
    await wait(t, () => find.byType(TripMediaGrid).evaluate().isNotEmpty);
    expect(has('كما أضافها المكتب'), findsOneWidget);
    final g = t.widget<TripMediaGrid>(find.byType(TripMediaGrid));
    expect(g.images, isNotEmpty);
    expect(g.thumbs!.length, g.images.length);
    await t.pump(const Duration(seconds: 1));
    await shot(t, 'ai-photos');
    final tile = find.descendant(of: find.byType(TripMediaGrid), matching: find.byType(InkWell)).first;
    await t.ensureVisible(tile);
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(tile);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('1 / ${g.images.length}'), findsOneWidget);
    await end(t);
  }, skip: skip);

  testWidgets('a new number is proved by the code inside the chat, then booked', (t) async {
    await state(t); // fonts and place
    SharedPreferences.setMockInitialValues({});
    final phone = '5${DateTime.now().millisecondsSinceEpoch.toString().substring(5)}'.substring(0, 9);
    final s = _LocalCodes();
    expect(s.isLoggedIn, false);
    AssistantService.current = AssistantChat();
    await t.runAsync(() => AssistantService.refresh(s));
    await show(t, s, const AssistantScreen());
    await say(t, 'عمره من الرياض 3 ايام 10 فبراير 2027 لشخصين من رواد بلس غرفة مشتركة');
    await say(t, 'احجز الاولى');
    await say(t, 'محمد العتيبي 0$phone');
    await say(t, '1');
    await t.ensureVisible(find.text('أكّد الحجز'));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('أكّد الحجز'));
    await wait(t, () => has('اكتب رمز التأكيد').evaluate().isNotEmpty);
    await t.pump(const Duration(milliseconds: 300));
    await shot(t, 'ai-code');
    late String code;
    await t.runAsync(() async => code = await _codeOf(phone));
    final box = find.byWidgetPredicate((w) => w is TextField && w.maxLength == 4);
    await t.enterText(box, code == '1111' ? '2222' : '1111');
    await wait(t, () => has('غير صحيح').evaluate().isNotEmpty);
    expect(s.isLoggedIn, false);
    await shot(t, 'ai-code-wrong');
    // the right code, written in the chat box with Arabic digits
    await t.enterText(find.byType(TextField).last, [for (final c in code.split('')) '٠١٢٣٤٥٦٧٨٩'[int.parse(c)]].join());
    await t.testTextInput.receiveAction(TextInputAction.send);
    await wait(t, () => has('تم الحجز بنجاح').evaluate().isNotEmpty || has('لم يكتمل').evaluate().isNotEmpty);
    expect(has('تم الحجز بنجاح'), findsWidgets);
    expect(s.isLoggedIn, true);
    await end(t);
  }, skip: skip);

  testWidgets('a Ramadan day is booked inside the chat at the price shown', (t) async {
    final s = await state(t);
    AssistantService.current = AssistantChat();
    await t.runAsync(() => AssistantService.refresh(s));
    expect(AssistantService.start.value, isNotNull);
    await show(t, s, const AssistantScreen());
    await shot(t, 'ai-hello');
    await say(t, 'عمره من الرياض 3 ايام 10 فبراير 2027 لشخصين من رواد بلس غرفة مشتركة');
    await shot(t, 'ai-cards');
    await say(t, 'احجز الاولى');
    if (has('الاسم الأول والعائلة').evaluate().isNotEmpty) await say(t, 'محمد العتيبي 0551234567');
    await shot(t, 'ai-pay');
    await say(t, '1');
    await shot(t, 'ai-confirm');
    final book = AssistantService.current.items.last['b'] as Map;
    debugPrint('book ${book['rows']} shown ${(book['data'] as Map)['shown_total']}');
    await t.ensureVisible(has('أكّد الحجز').last);
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(has('أكّد الحجز').last);
    await wait(t, () => has('تم الحجز بنجاح').evaluate().isNotEmpty || has('حدّث التطبيق').evaluate().isNotEmpty || has('لم يكتمل').evaluate().isNotEmpty);
    expect(has('تم الحجز بنجاح'), findsWidgets);
    expect(has('300 SAR'), findsWidgets);
    await t.pump(const Duration(milliseconds: 500));
    await shot(t, 'ai-done');
    // back in the chat: booked once, the confirm button is gone
    t.state<NavigatorState>(find.byType(Navigator).first).pop();
    await t.pump(const Duration(seconds: 1));
    expect(has('تم تسجيل حجزك'), findsOneWidget);
    expect(find.text('أكّد الحجز'), findsNothing);
    expect(has('تابع حجزك'), findsOneWidget);
    late List<AssistantChat> h;
    await t.runAsync(() async => h = await AssistantService.history());
    expect(h.first.ref, isNotEmpty);
    expect(h.first.summary, isNotEmpty);
    expect(jsonEncode(h.first.toJson()), isNot(contains('العتيبي')));
    // the saved conversation opens again from the list
    AssistantService.current = AssistantChat();
    await show(t, s, const AssistantScreen());
    await wait(t, () => has('أكمل آخر محادثة').evaluate().isNotEmpty);
    await t.tap(find.byTooltip('محادثاتي السابقة'));
    await wait(t, () => has('تم الحجز').evaluate().isNotEmpty);
    await t.pump(const Duration(milliseconds: 500));
    await shot(t, 'ai-history');
    await t.tap(find.byType(ListTile).first);
    await t.pump(const Duration(milliseconds: 600));
    expect(has('حدّث الرحلات والأسعار'), findsOneWidget);
    expect(has('اليوم'), findsWidgets);
    expect(has('تابع حجزك'), findsOneWidget);
    await shot(t, 'ai-reopened');
    await end(t);
  }, skip: skip);
}
