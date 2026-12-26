import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../state/app_state.dart';
import '../state/country_state.dart';
import 'api_client.dart';

/// First screen of the assistant, from the server (`GET /assistant`).
class AssistantStart {
  final String welcome;
  final String hint;
  final String example;
  final List<Map<String, dynamic>> starters;
  const AssistantStart(this.welcome, this.hint, this.example, this.starters);
}

/// One conversation. [items] holds `{u: text}` (customer) and `{b: block}` (answer),
/// [state] is the server's memory of it and travels with every message.
class AssistantChat {
  String id;
  DateTime at;
  String title;
  Map<String, dynamic> state;
  List<Map<String, dynamic>> items;
  List<Map<String, dynamic>> summary;
  List<Map<String, dynamic>> chips;

  /// Step of the open booking (1–4), 0 when none is open.
  int step = 0;

  /// Number of the booking made in this conversation, shown in the list of conversations.
  String ref;

  /// The request before the booking steps hid it, so a saved conversation opens with its conditions.
  List<Map<String, dynamic>> lastSummary = const [];

  AssistantChat({
    String? id,
    DateTime? at,
    this.title = '',
    this.ref = '',
    Map<String, dynamic>? state,
    List<Map<String, dynamic>>? items,
    List<Map<String, dynamic>>? summary,
    List<Map<String, dynamic>>? chips,
  })  : id = id ?? DateTime.now().microsecondsSinceEpoch.toRadixString(36),
        at = at ?? DateTime.now(),
        state = state ?? {},
        items = items ?? [],
        summary = summary ?? [],
        chips = chips ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'at': at.millisecondsSinceEpoch,
        'title': title,
        'ref': ref,
        'state': state,
        'items': items,
        'summary': summary.isEmpty ? lastSummary : summary,
      };

  factory AssistantChat.fromJson(Map<String, dynamic> j) => AssistantChat(
        id: '${j['id']}',
        at: DateTime.fromMillisecondsSinceEpoch(j['at'] as int),
        title: '${j['title'] ?? ''}',
        ref: '${j['ref'] ?? ''}',
        state: Map<String, dynamic>.from(j['state'] as Map? ?? {}),
        items: maps(j['items']),
        summary: maps(j['summary']),
      );

  /// Questions of earlier booking steps disappear once the customer moves on.
  void dropSteps() => items.removeWhere((i) {
        final b = i['b'];
        return b is Map &&
            (b['t'] == 'pay' || b['t'] == 'form' || b['t'] == 'when' || (b['t'] == 'book' && b['done'] == null));
      });

  static List<Map<String, dynamic>> maps(dynamic v) => [
        if (v is List)
          for (final e in v)
            if (e is Map) Map<String, dynamic>.from(e),
      ];
}

/// 2026-12-25 «مساعد عمرة واي» in the app: same brain as omraway.com's assistant.
class AssistantService {
  AssistantService._();

  /// null while the server keeps the assistant closed for this user: no entry is shown.
  static final start = ValueNotifier<AssistantStart?>(null);

  /// The open conversation; kept while the app runs so leaving the page loses nothing.
  static AssistantChat current = AssistantChat();

  static const _historyKey = 'assistant_history_v1';
  static const _keepChats = 30, _keepItems = 40, _keepDays = 30;
  static final String _sid =
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}app';
  static int _seq = 0;

  static Map<String, dynamic> get _place => {
        if (CountryState.selected.value != null)
          'country_code': CountryState.selected.value!.code,
        if (CountryState.selectedCityId.value != null)
          'city_id': CountryState.selectedCityId.value,
      };

  static Future<void> refresh(AppState app) async {
    final seq = ++_seq;
    try {
      final r = await app.api.get('/assistant', _place) as Map<String, dynamic>;
      if (seq != _seq) return;
      start.value = r['open'] == true
          ? AssistantStart('${r['welcome'] ?? ''}', '${r['hint'] ?? ''}',
              '${r['example'] ?? ''}', AssistantChat.maps(r['starters']))
          : null;
    } on ApiException {
      if (seq == _seq) start.value = null;
    } catch (_) {
      // offline: keep what we had
    }
  }

  static Future<Map<String, dynamic>> send(AppState app,
      {String? text, Map<String, dynamic>? patch, required Map<String, dynamic> state}) async {
    final r = await app.api.post('/assistant/message', {
      ..._place,
      'sid': _sid,
      'ui': 2, // knows the two room buttons
      'state': state,
      if (patch != null) 'patch': patch else 'text': text,
    }).timeout(const Duration(seconds: 30));
    if (r is! Map<String, dynamic> || r['blocks'] is! List) {
      throw ApiException(500, 'حصل خطأ. حاول مرة ثانية.');
    }
    return r;
  }

  // ── saved conversations (this phone only) ──

  static Future<List<AssistantChat>> history() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_historyKey);
      if (raw == null) return [];
      final limit = DateTime.now().subtract(const Duration(days: _keepDays));
      return AssistantChat.maps(jsonDecode(raw))
          .map(AssistantChat.fromJson)
          .where((c) => c.items.isNotEmpty && c.at.isAfter(limit))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _write(List<AssistantChat> list) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_historyKey,
        jsonEncode([for (final c in list.take(_keepChats)) c.toJson()]));
  }

  static final _phone = RegExp(r'[\d٠-٩][\d٠-٩\s\-()]{5,}[\d٠-٩]');
  static final _mail = RegExp(r'\S+@\S+');

  /// The saved copy never holds the customer's name, number or email, nor an unfinished booking.
  static Future<void> save(AssistantChat c) async {
    if (c.items.isEmpty) return;
    c.at = DateTime.now();
    final me = c.state['me'];
    final names = [
      if (me is Map && me['name'] is String)
        for (final w in (me['name'] as String).split(' '))
          if (w.length > 2) w
    ];
    bool private(String t) => _phone.hasMatch(t) || _mail.hasMatch(t) || names.any(t.contains);
    final items = <Map<String, dynamic>>[];
    for (final i in c.items) {
      final b = i['b'];
      if (i['u'] is String) {
        items.add({'u': i['p'] != null || private(i['u'] as String) ? '(بياناتي)' : i['u']});
      } else if (b is Map) {
        if (const ['pay', 'form', 'when'].contains(b['t']) || (b['t'] == 'book' && b['done'] == null)) continue;
        if (b['t'] == 'text' && names.any('${b['text']}'.contains)) continue;
        items.add({
          'b': b['t'] != 'book'
              ? b
              : {
                  ...b,
                  'rows': [
                    for (final r in b['rows'] as List)
                      if (r is List && r[0] != 'الاسم' && r[0] != 'الواتساب') r
                  ]
                }
        });
      }
    }
    if (items.isEmpty) return;
    final state = {...c.state}
      ..remove('me')
      ..remove('bk')
      ..remove('pending');
    final cut = items.length > _keepItems ? items.sublist(items.length - _keepItems) : items;
    final copy = AssistantChat.fromJson({...c.toJson(), 'items': cut, 'state': state});
    if (copy.title.isEmpty || private(copy.title)) {
      copy.title = 'محادثة';
    }
    final rest = (await history()).where((x) => x.id != c.id);
    await _write([copy, ...rest]);
  }

  static Future<void> remove(String id) async =>
      _write((await history()).where((x) => x.id != id).toList());

  static Future<void> removeAll() => _write([]);
}
