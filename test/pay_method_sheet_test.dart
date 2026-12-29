import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rihlaty_mobile/state/app_state.dart';
import 'package:rihlaty_mobile/widgets/pay_method_sheet.dart';

const _options = PayOptions(currency: 'SAR', items: [
  PayOption(method: 'mada', feePercent: 0, total: '22.00'),
  PayOption(method: 'visa', feePercent: 4, total: '22.88'),
  PayOption(method: 'apple_pay_mada', feePercent: 0, total: '22.00'),
  PayOption(method: 'apple_pay', feePercent: 4, total: '22.88'),
  PayOption(method: 'tamara', feePercent: 8.8, total: '23.94'),
]);

void main() {
  Future<List<String?>> open(WidgetTester tester) async {
    final picked = <String?>[];
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async =>
              picked.add(await showPayMethodSheet(context, _options)),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return picked;
  }

  testWidgets('Android: no Apple Pay, other cards show the fee total',
      (tester) async {
    final picked = await open(tester);
    expect(find.text('22.00 SAR'), findsOneWidget);
    expect(find.text('22.88 SAR'), findsOneWidget);
    await tester.tap(find.text('22.88 SAR'));
    await tester.pumpAndSettle();
    expect(picked, ['visa']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('iPhone: Apple Pay with mada is free, other cards carry the fee',
      (tester) async {
    final picked = await open(tester);
    expect(find.text('22.00 SAR'), findsNWidgets(2));
    expect(find.text('22.88 SAR'), findsNWidgets(2));
    await tester.tap(find.text('22.88 SAR').last);
    await tester.pumpAndSettle();
    expect(picked, ['apple_pay']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('Tamara: shows its total without the percent', (tester) async {
    final picked = await open(tester);
    expect(find.text('23.94 SAR'), findsOneWidget);
    expect(find.textContaining('8.8'), findsNothing);
    await tester.ensureVisible(find.text('23.94 SAR'));
    await tester.tap(find.text('23.94 SAR'));
    await tester.pumpAndSettle();
    expect(picked, ['tamara']);
  }, variant: const TargetPlatformVariant(
      {TargetPlatform.android, TargetPlatform.iOS}));
}
