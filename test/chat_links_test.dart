// Places, links and notification taps in the chat, on made-up data. --dart-define=SHOTS=<folder> also draws the page (real map).
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:rihlaty_mobile/services/notification_router.dart';
import 'package:rihlaty_mobile/state/app_state.dart';
import 'package:rihlaty_mobile/widgets/chat_media.dart';
import 'package:rihlaty_mobile/widgets/whatsapp_chat.dart';

const _shots = String.fromEnvironment('SHOTS');

void main() {
  void mocks(WidgetTester t) {
    for (final c in ['com.llfbandit.record/messages', 'com.llfbandit.record/events', 'xyz.luan/audioplayers', 'xyz.luan/audioplayers.global', 'plugins.flutter.io/path_provider']) {
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel(c), (_) async => null);
    }
  }

  testWidgets('place, map link, site link, phone', (t) async {
    mocks(t);
    if (_shots.isNotEmpty) HttpOverrides.global = null;
    t.view.physicalSize = const Size(780, 1900);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    for (final f in ['Regular', 'SemiBold', 'Bold']) {
      final d = File('D:/umra/omra_admin-flutter/assets/fonts/IBMPlexSansArabic-$f.ttf').readAsBytesSync();
      await (FontLoader('ar')..addFont(Future.value(ByteData.sublistView(d)))).load();
    }
    await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    Map<String, dynamic> m(int id, bool mine, String type, String? text, [Map<String, dynamic> x = const {}]) =>
        {'id': id, 'mine': mine, 'type': type, 'text': text, 'time': '9:3$id م', 'day': '2027-01-01', 'read': true, ...x};
    final backend = ChatBackend(
        send: (f, {bytes, fileName}) async => {},
        load: (after) async => {
              'chat': {'title': 'مكتب الضياء', 'ref': 'OMR-879', 'subtitle': 'الرياض إلى مكة', 'can_send': true},
              'last_read_mine': 9,
              'messages': after > 0
                  ? []
                  : [
                      m(1, true, 'location', 'طريق العروبة، الورود، الرياض', {'lat': 24.7136, 'lng': 46.6753}),
                      m(2, false, 'text', 'نلتقي هنا https://maps.app.goo.gl/AbC', {'lat': 21.4225, 'lng': 39.8262, 'link': {'url': 'https://maps.app.goo.gl/AbC', 'host': 'maps.app.goo.gl', 'map': true}}),
                      m(3, false, 'text', 'تفاصيل الرحلة https://omraway.com/ar وكلمني 0551234567',
                          {'link': {'url': 'https://omraway.com/ar', 'host': 'omraway.com', 'title': 'طريق العمرة | حملات عمرة ومكاتب عمرة', 'desc': 'قارن أسعار العمرة واحجز', 'image': 'https://omraway.com/front/images/brand/omraway-logo-v3.png'}}),
                      m(4, true, 'text', 'تمام، شكرًا'),
                    ],
            });
    final key = GlobalKey();
    await t.pumpWidget(RepaintBoundary(
        key: key,
        child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(fontFamily: 'ar'),
            builder: (_, c) => Directionality(textDirection: TextDirection.rtl, child: c!),
            home: WaChatScreen(backend: backend))));
    for (var i = 0; i < (_shots.isEmpty ? 2 : 25); i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.byType(ChatMap), findsNWidgets(2));
    expect(find.byType(ChatLinkCard), findsOneWidget);
    expect(find.text('طريق العروبة، الورود، الرياض'), findsOneWidget);
    expect(t.takeException(), isNull);
    if (_shots.isNotEmpty) {
      await t.runAsync(() async {
        final img = await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage(pixelRatio: 1.3);
        File('$_shots/chat.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      });
    }
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a tap that starts the app waits for the session, then opens that chat once', (t) async {
    mocks(t);
    final s = AppState()..sessionLoading = true;
    openNotificationTarget({'type': 'chat', 'booking_id': '55'}); // before the first page exists
    await t.pumpWidget(ChangeNotifierProvider.value(value: s, child: MaterialApp(navigatorKey: navigatorKey, home: const Text('home'))));
    await t.pump(const Duration(seconds: 3));
    expect(find.byType(WaChatScreen), findsNothing);
    s
      ..isLoggedIn = true
      ..sessionLoading = false;
    await t.pump(const Duration(milliseconds: 200));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(WaChatScreen), findsOneWidget);
    openNotificationTarget({'type': 'chat', 'booking_id': '55'});
    await t.pump(const Duration(milliseconds: 200));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(WaChatScreen, skipOffstage: false), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 30));
  });
}
