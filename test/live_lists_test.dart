// Reads trip lists saved from the live site: every trip must become a card. flutter test ... --dart-define=LISTS=<folder>
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:rihlaty_mobile/models/api_trip.dart';
import 'package:rihlaty_mobile/models/trip.dart';

const _dir = String.fromEnvironment('LISTS');
void main() {
  test('live lists open in this version', () {
    for (final f in Directory(_dir).listSync().whereType<File>()) {
      final j = jsonDecode(f.readAsStringSync());
      dynamic d = j is Map ? j['data'] : j;
      if (d == null) d = (j as Map)['trips'];
      if (d is Map) d = d['data'] ?? d['trips'];
      final l = [for (final x in d as List) ApiTrip.fromJson(x as Map<String, dynamic>)];
      final c = expandRoomCards(l.map((t) => t.toTrip()));
      // ignore: avoid_print
      print('${f.uri.pathSegments.last}: ${l.length} trips, ${c.length} cards, beds ${l.where((t) => t.bedOptions.isNotEmpty).length}');
      expect(l, isNotEmpty);
      expect(c.every((t) => RegExp(r'[1-9]').hasMatch(t.price)), isTrue);
    }
  }, skip: _dir.isEmpty);
}
