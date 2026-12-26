// Real run against the local copy of the site (never the live one):
// flutter test test/chat_fab_test.dart --dart-define=API_BASE=http://127.0.0.1:8766/api/v1/front --dart-define=TOKENS=<json file> --dart-define=SHOTS=<folder>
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
import 'package:rihlaty_mobile/app_shell.dart';
import 'package:rihlaty_mobile/screens/assistant/assistant_screen.dart';
import 'package:rihlaty_mobile/widgets/bottom_nav_bar.dart';
import 'package:rihlaty_mobile/widgets/chat_fab.dart';
import 'package:rihlaty_mobile/state/app_state.dart';
import 'package:rihlaty_mobile/state/country_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tokens = String.fromEnvironment('TOKENS'), _shots = String.fromEnvironment('SHOTS'), _base = String.fromEnvironment('API_BASE');


void main() {
  final skip = !_base.startsWith('http://127.0.0.1');

  Future<AppState> state(WidgetTester t, {Size size = const Size(390, 844), String code = 'SA', String who = 'pilgrim'}) async {
    HttpOverrides.global = null;
    for (final c in ['com.llfbandit.record/messages', 'xyz.luan/audioplayers', 'xyz.luan/audioplayers.global', 'com.llfbandit.record/events']) {
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel(c), (_) async => null);
    }
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({'rihlaty_api_token': (jsonDecode(File(_tokens).readAsStringSync()) as Map)[who] as String});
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

  testWidgets('green chat button over the bottom bar on every tab', (t) async {
    final s = await state(t);
    await show(t, s, const AppShell());
    final fab = find.descendant(of: find.byType(ChatFab), matching: find.byType(FloatingActionButton));
    await wait(t, () => fab.evaluate().isNotEmpty);
    await t.pump(const Duration(seconds: 1));
    final nav = t.getRect(find.byType(AppBottomNavBar));
    expect(t.getCenter(fab).dx, lessThan(100));
    expect(t.getRect(fab).bottom, lessThanOrEqualTo(nav.top + AppBottomNavBar.rise));
    await shot(t, 'chat-cust-home');
    await t.tap(find.descendant(of: find.byType(AppBottomNavBar), matching: find.text(AppBottomNavBar.items.last.label)));
    await t.pump(const Duration(seconds: 1));
    await shot(t, 'chat-cust-more');
    await t.tap(fab);
    // one open chat opens at once; several open the list first
    await wait(t, () => has('اكتب رسالة').evaluate().isNotEmpty || has('المحادثات').evaluate().isNotEmpty && has('رواد بلس').evaluate().isNotEmpty);
    if (has('اكتب رسالة').evaluate().isEmpty) await t.tap(has('رواد بلس').first);
    await wait(t, () => has('اكتب رسالة').evaluate().isNotEmpty);
    await t.pump(const Duration(seconds: 1));
    await shot(t, 'chat-cust-talk');
    expect(has('أرقام الجوال'), findsNothing);
    final clip = t.getCenter(find.byIcon(Icons.attach_file_rounded)).dy;
    expect(t.getCenter(find.byIcon(Icons.photo_camera_outlined)).dy, closeTo(clip, 0.6)); // the box: icons and round button on one line
    expect(t.getCenter(find.byIcon(Icons.mic_rounded)).dy, closeTo(clip, 0.6));
    expect(t.takeException(), isNull);
    await end(t);
  }, skip: skip);

  testWidgets('the trip has ended: no button, even with an unread message', (t) async {
    final s = await state(t, who: 'ended');
    await show(t, s, const Scaffold(body: ChatFab(tab: 0)));
    for (var i = 0; i < 40; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(FloatingActionButton), findsNothing);
    await end(t);
  }, skip: skip);

  testWidgets('رفيق banner on the home page, and a ready question opens the chat', (t) async {
    final s = await state(t);
    await show(t, s, const AppShell());
    await wait(t, () => has('رفيق المساعد الذكي').evaluate().isNotEmpty && find.byType(FloatingActionButton).evaluate().isNotEmpty);
    await shot(t, 'rafiq-search');
    await t.tap(find.descendant(of: find.byType(AppBottomNavBar), matching: find.text(AppBottomNavBar.items.first.label)));
    await wait(t, () => find.text('أقرب رحلة عمرة').evaluate().isNotEmpty);
    await t.pump(const Duration(seconds: 1));
    await shot(t, 'rafiq-home');
    final fab = t.getRect(find.byType(FloatingActionButton)), nav = t.getRect(find.byType(AppBottomNavBar));
    expect(fab.left, lessThan(30));
    expect(fab.bottom, lessThanOrEqualTo(nav.top + AppBottomNavBar.rise));
    await t.tap(find.text('أقرب رحلة عمرة').first);
    await wait(t, () => find.descendant(of: find.byType(AssistantScreen), matching: has('من أي مدينة')).evaluate().isNotEmpty && find.byType(AssistantScreen).evaluate().isNotEmpty);
    await t.pump(const Duration(seconds: 1));
    await shot(t, 'rafiq-chat');
    expect(t.takeException(), isNull);
    await end(t);
  }, skip: skip);

  testWidgets('signed out: no button', (t) async {
    final s = await state(t);
    s.isLoggedIn = false;
    await show(t, s, const Scaffold(body: ChatFab(tab: 0)));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(FloatingActionButton), findsNothing);
    await end(t);
  }, skip: skip);
}
