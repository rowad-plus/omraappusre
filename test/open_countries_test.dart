import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:rihlaty_mobile/data/country_catalog.dart';
import 'package:rihlaty_mobile/state/app_state.dart';
import 'package:rihlaty_mobile/state/country_state.dart';
import 'package:rihlaty_mobile/widgets/country_picker_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> open(WidgetTester t) async {
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(ChangeNotifierProvider(
        create: (_) => AppState(),
        child: MaterialApp(home: Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => openCountryPickerSheet(c), child: const Text('go')))))));
    await t.tap(find.text('go'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
  }

  setUp(() => CountryCatalog.openCodes.value = {'EG', 'SA'});

  testWidgets('only countries with offices are listed; a new one appears by itself', (t) async {
    CountryState.selected.value = null;
    await open(t);
    expect(find.byType(ListTile), findsNWidgets(2));
    CountryCatalog.openCodes.value = {'EG', 'SA', 'KW'};
    await t.pump();
    expect(find.byType(ListTile), findsNWidgets(3));
  });

  testWidgets('a saved country without offices is not offered', (t) async {
    CountryState.selected.value = CountryCatalog.kuwait;
    await open(t);
    expect(find.byType(ListTile), findsNWidgets(2));
    expect(find.text(CountryCatalog.kuwait.flagEmoji), findsNothing);
  });

  test('unknown codes from the server are ignored', () {
    CountryCatalog.openCodes.value = {'SA', 'ZZ'};
    expect(CountryCatalog.open.map((c) => c.code), ['SA']);
    expect(CountryCatalog.isOpen(null), false);
  });
}
