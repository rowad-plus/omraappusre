// ticket-chat-20261219: WhatsApp-style booking chat (office <-> pilgrim). Shared, unchanged, by the
// customer app and the business app — each app passes a [ChatBackend] wired to its own API client.
// Text, photos (camera/gallery), current location, the trip's meeting point and hold-to-record voice notes. Polls every 3 s while open (+ FCM push).
import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:url_launcher/url_launcher.dart';

class WaColors {
  static const bar = Color(0xFF008069);
  static const bg = Color(0xFFEFEAE2);
  static const mine = Color(0xFFD9FDD3);
  static const other = Colors.white;
  static const green = Color(0xFF25D366);
  static const tick = Color(0xFF53BDEB);
  static const meta = Color(0xFF667781);
  static const text = Color(0xFF111B21);
}

/// API glue. [load] → {chat:{title,subtitle,avatar,note,can_send}, messages:[…], last_read_mine}.
/// [send] → the stored message map; throw any exception whose toString() is a user message.
/// Leaves a chat screen back to the app. Works even when the chat is the only route on its navigator
/// (e.g. opened straight from a notification): then it falls back to the root navigator.
void waClose(BuildContext context) {
  final nav = Navigator.of(context);
  if (nav.canPop()) {
    nav.pop();
  } else {
    Navigator.of(context, rootNavigator: true).maybePop();
  }
}

class ChatBackend {
  final Future<Map<String, dynamic>> Function(int after) load;
  final Future<Map<String, dynamic>> Function(Map<String, String> fields, {List<int>? bytes, String? fileName}) send;

  /// chat-booking-20261230: «ادفع الآن» inside the chat, shown while the server says chat.pay_due.
  final Future<void> Function(BuildContext context)? pay;
  const ChatBackend({required this.load, required this.send, this.pay});
}

class ChatListBackend {
  final Future<Map<String, dynamic>> Function() load;
  const ChatListBackend({required this.load});
}

String _dayLabel(String day) {
  final d = DateTime.tryParse(day);
  if (d == null) return day;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(DateTime(d.year, d.month, d.day)).inDays;
  if (diff == 0) return 'اليوم';
  if (diff == 1) return 'أمس';
  return '${d.day}/${d.month}/${d.year}';
}

String _mmss(int s) => '${(s ~/ 60)}:${(s % 60).toString().padLeft(2, '0')}';

Widget _avatar(String? url, String title, {double r = 19}) {
  final letter = title.trim().isEmpty ? '؟' : title.trim().characters.first;
  return CircleAvatar(
    radius: r,
    backgroundColor: const Color(0xFFDFE5E7),
    foregroundImage: (url != null && url.isNotEmpty) ? NetworkImage(url) : null,
    child: Text(letter, style: TextStyle(color: WaColors.bar, fontWeight: FontWeight.w700, fontSize: r * .8)),
  );
}

// ═══════════════════════════════ chat list ═══════════════════════════════

class WaChatListScreen extends StatefulWidget {
  final String title;
  final ChatListBackend backend;
  final ChatBackend Function(int bookingId) chatFor;
  final String emptyText;
  const WaChatListScreen({super.key, required this.title, required this.backend, required this.chatFor, required this.emptyText});

  @override
  State<WaChatListScreen> createState() => _WaChatListScreenState();
}

class _WaChatListScreenState extends State<WaChatListScreen> {
  List<Map<String, dynamic>> rows = [];
  bool loading = true;
  String? error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => _load(quiet: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    try {
      final r = await widget.backend.load();
      if (!mounted) return;
      setState(() {
        rows = ((r['data'] as List?) ?? []).map((e) => (e as Map).cast<String, dynamic>()).toList();
        loading = false;
        error = null;
      });
    } catch (e) {
      if (!mounted || quiet) return;
      setState(() { loading = false; error = e.toString(); });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: WaColors.bar,
          foregroundColor: Colors.white,
          elevation: 0,
          automaticallyImplyLeading: false,
          leading: IconButton(
            tooltip: 'رجوع',
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            onPressed: () => waClose(context),
          ),
          title: Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.white)),
        ),
        body: loading
            ? const Center(child: CircularProgressIndicator(color: WaColors.bar))
            : RefreshIndicator(
                color: WaColors.bar,
                onRefresh: _load,
                child: rows.isEmpty
                    ? ListView(children: [
                        const SizedBox(height: 120),
                        const Icon(Icons.chat_bubble_outline, size: 64, color: Color(0xFFB0BEC5)),
                        const SizedBox(height: 12),
                        Center(child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: Text(error ?? widget.emptyText, textAlign: TextAlign.center, style: const TextStyle(color: WaColors.meta, fontSize: 15)),
                        )),
                      ])
                    : ListView.separated(
                        itemCount: rows.length,
                        separatorBuilder: (_, __) => const Divider(height: 1, indent: 76, color: Color(0xFFE9EDEF)),
                        itemBuilder: (_, i) => _row(rows[i]),
                      ),
              ),
      ),
    );
  }

  Widget _row(Map<String, dynamic> r) {
    final last = (r['last'] as Map?)?.cast<String, dynamic>();
    final unread = (r['unread'] as num?)?.toInt() ?? 0;
    final title = '${r['title'] ?? ''}';
    return InkWell(
      onTap: () async {
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => WaChatScreen(backend: widget.chatFor((r['booking_id'] as num).toInt()))));
        _load(quiet: true);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(children: [
          _avatar(r['avatar'] as String?, title, r: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Row(children: [
                  Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: WaColors.text))),
                  // chat-list-20261225: «لم يتم» = booked but not paid
                  if ('${r['tag'] ?? ''}'.isNotEmpty)
                    Container(
                      margin: const EdgeInsetsDirectional.only(start: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                      decoration: BoxDecoration(color: const Color(0xFFFFF1E0), borderRadius: BorderRadius.circular(10)),
                      child: Text('${r['tag']}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFFB45309))),
                    ),
                ])),
                const SizedBox(width: 8), Text(last?['time'] ?? '', style: TextStyle(fontSize: 12, color: unread > 0 ? WaColors.green : WaColors.meta)),
              ]),
              const SizedBox(height: 3),
              Row(children: [
                if (last != null && last['mine'] == true) ...[
                  Icon(Icons.done_all, size: 17, color: last['read'] == true ? WaColors.tick : WaColors.meta),
                  const SizedBox(width: 3),
                ],
                Expanded(child: Text(
                  last?['text'] ?? '${r['ref'] ?? ''} · ${r['subtitle'] ?? ''}',
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, color: WaColors.meta),
                )),
                // chat-list-20261225: the trip ended or the booking was cancelled
                if (r['open'] == false)
                  const Padding(padding: EdgeInsetsDirectional.only(start: 6), child: Icon(Icons.lock_outline, size: 16, color: WaColors.meta)),
                if (unread > 0)
                  Container(
                    margin: const EdgeInsetsDirectional.only(start: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(color: WaColors.green, borderRadius: BorderRadius.circular(12)),
                    child: Text('$unread', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

// ═══════════════════════════════ chat screen ═══════════════════════════════

class WaChatScreen extends StatefulWidget {
  final ChatBackend backend;
  const WaChatScreen({super.key, required this.backend});

  @override
  State<WaChatScreen> createState() => _WaChatScreenState();
}

class _Msg {
  Map<String, dynamic> d;
  String state; // sent | sending | failed
  final Map<String, String>? retryFields;
  final List<int>? retryBytes;
  final String? retryName;
  _Msg(this.d, {this.state = 'sent', this.retryFields, this.retryBytes, this.retryName});
  int get id => (d['id'] as num).toInt();
}

class _WaChatScreenState extends State<WaChatScreen> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final List<_Msg> _msgs = [];
  Map<String, dynamic> _chat = {};
  bool _loading = true;
  String? _error;
  Timer? _poll;
  int _tempId = -1;
  bool _busyPoll = false;

  // voice
  final AudioRecorder _rec = AudioRecorder();
  bool _recording = false;
  bool _cancelHint = false;
  int _recSecs = 0;
  Timer? _recTimer;
  DateTime? _recStart;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
    _load(initial: true);
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _recTimer?.cancel();
    _rec.dispose();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  int get _lastServerId => _msgs.where((m) => m.id > 0).fold(0, (a, m) => m.id > a ? m.id : a);

  Future<void> _load({bool initial = false}) async {
    if (_busyPoll) return;
    _busyPoll = true;
    try {
      final r = await widget.backend.load(initial ? 0 : _lastServerId);
      if (!mounted) return;
      final incoming = ((r['messages'] as List?) ?? []).map((e) => (e as Map).cast<String, dynamic>()).toList();
      final lastRead = (r['last_read_mine'] as num?)?.toInt() ?? 0;
      final had = _msgs.length;
      setState(() {
        _chat = ((r['chat'] as Map?) ?? _chat).cast<String, dynamic>();
        _loading = false;
        _error = null;
        final known = _msgs.map((m) => m.id).toSet();
        for (final m in incoming) {
          if (!known.contains((m['id'] as num).toInt())) _msgs.add(_Msg(m));
        }
        for (final m in _msgs) {
          if (m.id > 0 && m.d['mine'] == true && m.id <= lastRead) m.d['read'] = true;
        }
      });
      if (initial || _msgs.length != had) _toBottom();
    } catch (e) {
      if (mounted && initial) setState(() { _loading = false; _error = e.toString(); });
    } finally {
      _busyPoll = false;
    }
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    });
  }

  String _nowClock() {
    final t = TimeOfDay.now();
    final h = t.hourOfPeriod == 0 ? 12 : t.hourOfPeriod;
    return '$h:${t.minute.toString().padLeft(2, '0')} ${t.period == DayPeriod.am ? 'ص' : 'م'}';
  }

  Future<void> _send(Map<String, String> fields, {List<int>? bytes, String? fileName, Map<String, dynamic>? preview, _Msg? retry}) async {
    final now = DateTime.now();
    final msg = retry ?? _Msg({
      'id': _tempId--, 'mine': true, 'type': fields['type'], 'text': fields['body'],
      'lat': double.tryParse(fields['lat'] ?? ''), 'lng': double.tryParse(fields['lng'] ?? ''),
      'duration': int.tryParse(fields['duration'] ?? ''), 'time': _nowClock(),
      'day': '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}', 'read': false,
      ...?preview,
    }, state: 'sending', retryFields: fields, retryBytes: bytes, retryName: fileName);
    setState(() {
      msg.state = 'sending';
      if (retry == null) _msgs.add(msg);
    });
    _toBottom();
    try {
      final saved = await widget.backend.send(fields, bytes: bytes, fileName: fileName);
      if (!mounted) return;
      setState(() {
        final dup = _msgs.any((m) => m.id == (saved['id'] as num).toInt());
        if (dup) {
          _msgs.remove(msg);
        } else {
          msg.d = saved;
          msg.state = 'sent';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => msg.state = 'failed');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  void _sendText() {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    _text.clear();
    _send({'type': 'text', 'body': t});
  }

  // ── location ──
  Future<void> _pickAttachment() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
          child: Wrap(alignment: WrapAlignment.spaceEvenly, runSpacing: 14, spacing: 10, children: [
            _attachBtn(ctx, Icons.photo_library, const Color(0xFF7F66FF), 'المعرض', 'gallery'),
            _attachBtn(ctx, Icons.camera_alt, const Color(0xFFFF2E74), 'الكاميرا', 'camera'),
            _attachBtn(ctx, Icons.location_on, const Color(0xFF1FA855), 'موقعي', 'location'),
            _attachBtn(ctx, Icons.flag, const Color(0xFF02A698), 'نقطة التجمع', 'meeting'),
            _attachBtn(ctx, Icons.headphones, const Color(0xFFFF6E40), 'صوت', 'voice_hint'),
          ]),
        ),
      ),
    );
    if (choice == 'location') _sendLocation();
    if (choice == 'gallery') _sendImage(ImageSource.gallery);
    if (choice == 'camera') _sendImage(ImageSource.camera);
    if (choice == 'meeting') _send({'type': 'meeting'}, preview: {'text': 'نقطة التجمع…'});
    if (choice == 'voice_hint' && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اضغط مع الاستمرار على زر المايك للتسجيل، وارفع إصبعك للإرسال.')));
    }
  }

  Widget _attachBtn(BuildContext ctx, IconData icon, Color c, String label, String value) => InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.pop(ctx, value),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            CircleAvatar(radius: 28, backgroundColor: c, child: Icon(icon, color: Colors.white, size: 28)),
            const SizedBox(height: 8),
            Text(label, style: const TextStyle(color: WaColors.meta, fontSize: 13)),
          ]),
        ),
      );

  Future<void> _sendLocation() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        messenger.showSnackBar(const SnackBar(content: Text('شغّل خدمة الموقع (GPS) في جوالك أولاً.')));
        return;
      }
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      if (p == LocationPermission.denied || p == LocationPermission.deniedForever) {
        messenger.showSnackBar(SnackBar(
          content: const Text('اسمح للتطبيق بالوصول للموقع لإرسال موقعك.'),
          action: p == LocationPermission.deniedForever ? SnackBarAction(label: 'الإعدادات', onPressed: Geolocator.openAppSettings) : null,
        ));
        return;
      }
      messenger.showSnackBar(const SnackBar(content: Text('جاري تحديد موقعك…'), duration: Duration(seconds: 2)));
      final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)));
      if (!mounted) return;
      final ok = await showModalBottomSheet<bool>(
        context: context,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _MapPreview(lat: pos.latitude, lng: pos.longitude, height: 150),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(backgroundColor: Color(0xFF1FA855), child: Icon(Icons.my_location, color: Colors.white)),
                title: const Text('إرسال موقعك الحالي', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('دقة ${pos.accuracy.round()} متر'),
                onTap: () => Navigator.pop(ctx, true),
              ),
            ]),
          ),
        ),
      );
      if (ok == true) {
        _send({'type': 'location', 'lat': pos.latitude.toStringAsFixed(7), 'lng': pos.longitude.toStringAsFixed(7)});
      }
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('تعذّر تحديد موقعك، حاول مرة أخرى في مكان مفتوح.')));
    }
  }

  // ── photos ──
  Future<void> _sendImage(ImageSource src) async {
    try {
      final x = await ImagePicker().pickImage(source: src, imageQuality: 75, maxWidth: 1600, maxHeight: 1600);
      if (x == null) return;
      final bytes = await x.readAsBytes();
      final name = x.name.contains('.') ? x.name : 'photo.jpg';
      _send({'type': 'image'}, bytes: bytes, fileName: name, preview: {'local_image': x.path});
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(src == ImageSource.camera ? 'اسمح للتطبيق باستخدام الكاميرا لإرسال صورة.' : 'اسمح للتطبيق بالوصول للصور لإرسال صورة.')));
      }
    }
  }

  // ── voice ──
  Future<void> _startRec() async {
    try {
      if (!await _rec.hasPermission()) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اسمح للتطبيق باستخدام المايك لتسجيل رسالة صوتية.')));
        return;
      }
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _rec.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 48000, sampleRate: 44100, numChannels: 1), path: path);
      HapticFeedback.mediumImpact();
      _recStart = DateTime.now();
      setState(() { _recording = true; _cancelHint = false; _recSecs = 0; });
      _recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _recSecs = DateTime.now().difference(_recStart!).inSeconds);
        if (_recSecs >= 300) _stopRec(send: true);
      });
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذّر بدء التسجيل.')));
    }
  }

  Future<void> _stopRec({required bool send}) async {
    if (!_recording) return;
    _recTimer?.cancel();
    final secs = _recStart == null ? 0 : DateTime.now().difference(_recStart!).inMilliseconds / 1000.0;
    setState(() => _recording = false);
    String? path;
    try {
      path = await _rec.stop();
    } catch (_) {}
    if (!send || path == null) {
      if (path != null) { try { File(path).deleteSync(); } catch (_) {} }
      return;
    }
    if (secs < 1) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اضغط مع الاستمرار للتسجيل، وارفع إصبعك للإرسال.')));
      return;
    }
    final bytes = await File(path).readAsBytes();
    final dur = secs.round().clamp(1, 600);
    _send({'type': 'voice', 'duration': '$dur'}, bytes: bytes, fileName: 'voice.m4a', preview: {'local_path': path});
  }

  // ── build ──
  @override
  Widget build(BuildContext context) {
    final title = '${_chat['title'] ?? ''}';
    final canSend = _chat['can_send'] != false;
    final note = _chat['note'] as String?;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: WaColors.bg,
        appBar: AppBar(
          backgroundColor: WaColors.bar,
          foregroundColor: Colors.white,
          elevation: 0,
          automaticallyImplyLeading: false,
          leading: IconButton(
            tooltip: 'رجوع',
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            onPressed: () => waClose(context),
          ),
          titleSpacing: 0,
          title: Row(children: [
            _avatar(_chat['avatar'] as String?, title),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
                Text([_chat['ref'], _chat['subtitle']].where((e) => e != null && '$e'.isNotEmpty).join(' · '),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFD9F2EC), fontSize: 12.5)),
              ]),
            ),
          ]),
        ),
        body: Column(children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: WaColors.bar))
                : _error != null && _msgs.isEmpty
                    ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
                    : _list(note),
          ),
          if (widget.backend.pay != null && _chat['pay_due'] != null) _payBar('${_chat['pay_due']}'),
          if (canSend) _composer() else _readOnlyBar(note),
        ]),
      ),
    );
  }

  bool _paying = false;

  Widget _payBar(String due) => Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF7A5A12), foregroundColor: Colors.white, minimumSize: const Size.fromHeight(50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
          onPressed: _paying
              ? null
              : () async {
                  setState(() => _paying = true);
                  try {
                    await widget.backend.pay!(context);
                  } finally {
                    if (mounted) setState(() => _paying = false);
                  }
                  _load();
                },
          icon: const Icon(Icons.lock_outline, size: 20),
          label: Text('الرحلة متوفرة، ادفع $due ريال الآن', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
        ),
      );

  Widget _list(String? note) {
    // reversed list: index 0 = newest (bottom)
    final items = <Widget>[];
    String? prevDay;
    final widgets = <Widget>[];
    if (note != null) widgets.add(_systemChip('🔒 $note', yellow: true));
    for (var i = 0; i < _msgs.length; i++) {
      final m = _msgs[i];
      final day = '${m.d['day'] ?? ''}';
      if (day.isNotEmpty && day != prevDay) {
        widgets.add(_systemChip(_dayLabel(day)));
        prevDay = day;
      }
      final nextMine = i + 1 < _msgs.length ? _msgs[i + 1].d['mine'] == true : null;
      widgets.add(_bubble(m, tail: nextMine != (m.d['mine'] == true) || i + 1 == _msgs.length ? true : false));
    }
    if (_msgs.isEmpty) widgets.add(_systemChip('ابدأ المحادثة — اكتب رسالة أو أرسل صورة أو موقعك أو نقطة التجمع أو رسالة صوتية'));
    items.addAll(widgets.reversed);
    return ListView.builder(
      controller: _scroll,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      itemCount: items.length,
      itemBuilder: (_, i) => items[i],
    );
  }

  Widget _systemChip(String t, {bool yellow = false}) => Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          constraints: const BoxConstraints(maxWidth: 320),
          decoration: BoxDecoration(
            color: yellow ? const Color(0xFFFFEECD) : Colors.white,
            borderRadius: BorderRadius.circular(8),
            boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 1, offset: Offset(0, 1))],
          ),
          child: Text(t, textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: yellow ? const Color(0xFF54656F) : WaColors.meta)),
        ),
      );

  Widget _bubble(_Msg m, {required bool tail}) {
    final mine = m.d['mine'] == true;
    final type = '${m.d['type']}';
    final r = const Radius.circular(10);
    Widget meta = Row(mainAxisSize: MainAxisSize.min, children: [
      Text('${m.d['time'] ?? ''}', style: const TextStyle(fontSize: 11, color: WaColors.meta)),
      if (mine) ...[
        const SizedBox(width: 3),
        if (m.state == 'sending')
          const Icon(Icons.access_time, size: 14, color: WaColors.meta)
        else if (m.state == 'failed')
          const Icon(Icons.error_outline, size: 15, color: Colors.red)
        else
          Icon(Icons.done_all, size: 16, color: m.d['read'] == true ? WaColors.tick : WaColors.meta),
      ],
    ]);

    Widget content;
    if (type == 'image') {
      final local = m.d['local_image'] as String?;
      final url = m.d['image_url'] as String?;
      final img = local != null && (url == null || url.isEmpty)
          ? Image.file(File(local), width: 240, fit: BoxFit.cover)
          : Image.network(url ?? '', width: 240, fit: BoxFit.cover,
              loadingBuilder: (c, w, p) => p == null ? w : const SizedBox(width: 240, height: 200, child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: WaColors.bar))),
              errorBuilder: (c, e, s) => const SizedBox(width: 240, height: 140, child: Center(child: Icon(Icons.broken_image_outlined, color: WaColors.meta, size: 40))));
      final cap = '${m.d['text'] ?? ''}';
      content = Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
        GestureDetector(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _ImageViewer(url: url, local: local))),
          child: ClipRRect(borderRadius: BorderRadius.circular(8), child: ConstrainedBox(constraints: const BoxConstraints(maxHeight: 320), child: img)),
        ),
        if (cap.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(4, 6, 4, 0), child: Text(cap, style: const TextStyle(fontSize: 15, color: WaColors.text))),
        Padding(padding: const EdgeInsets.fromLTRB(4, 4, 4, 0), child: meta),
      ]);
    } else if (type == 'meeting') {
      final lat = (m.d['lat'] as num?)?.toDouble();
      final lng = (m.d['lng'] as num?)?.toDouble();
      void open() {
        if (lat != null && lng != null) {
          launchUrl(Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng'), mode: LaunchMode.externalApplication);
        }
      }
      content = SizedBox(
        width: 250,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(color: const Color(0xFF02A698), borderRadius: BorderRadius.circular(8)),
            child: const Row(children: [
              Icon(Icons.flag, color: Colors.white, size: 18),
              SizedBox(width: 6),
              Text('نقطة التجمع', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14.5)),
            ]),
          ),
          if (lat != null && lng != null) ...[
            const SizedBox(height: 6),
            GestureDetector(onTap: open, child: ClipRRect(borderRadius: BorderRadius.circular(8), child: _MapPreview(lat: lat, lng: lng, height: 120, width: 250))),
          ],
          if ('${m.d['text'] ?? ''}'.isNotEmpty)
            Padding(padding: const EdgeInsets.fromLTRB(2, 6, 2, 0), child: Text('${m.d['text']}', style: const TextStyle(fontSize: 14.5, color: WaColors.text, height: 1.4))),
          if (lat != null && lng != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: const Color(0xFF027EB5), padding: EdgeInsets.zero),
                onPressed: open,
                icon: const Icon(Icons.directions, size: 18),
                label: const Text('الاتجاهات في الخرائط'),
              ),
            ),
          Align(alignment: AlignmentDirectional.centerEnd, child: meta),
        ]),
      );
    } else if (type == 'location') {
      final lat = (m.d['lat'] as num?)?.toDouble();
      final lng = (m.d['lng'] as num?)?.toDouble();
      content = Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
        GestureDetector(
          onTap: lat == null ? null : () => launchUrl(Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng'), mode: LaunchMode.externalApplication),
          child: ClipRRect(borderRadius: BorderRadius.circular(8), child: _MapPreview(lat: lat ?? 0, lng: lng ?? 0, height: 140, width: 240)),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(4, 4, 4, 0), child: meta),
      ]);
    } else if (type == 'voice') {
      content = Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
        _VoiceNote(url: m.d['voice_url'] as String?, localPath: m.d['local_path'] as String?, seconds: (m.d['duration'] as num?)?.toInt() ?? 0, mine: mine),
        Padding(padding: const EdgeInsetsDirectional.only(start: 4, bottom: 2), child: meta),
      ]);
    } else {
      content = Wrap(alignment: WrapAlignment.end, crossAxisAlignment: WrapCrossAlignment.end, spacing: 8, children: [
        Text('${m.d['text'] ?? ''}', style: const TextStyle(fontSize: 15.5, color: WaColors.text, height: 1.35)),
        Padding(padding: const EdgeInsets.only(top: 4), child: meta),
      ]);
    }

    return Align(
      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: GestureDetector(
        onTap: m.state == 'failed' && m.retryFields != null
            ? () => _send(m.retryFields!, bytes: m.retryBytes, fileName: m.retryName, retry: m)
            : null,
        onLongPress: type == 'text'
            ? () {
                Clipboard.setData(ClipboardData(text: '${m.d['text'] ?? ''}'));
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم نسخ الرسالة'), duration: Duration(seconds: 1)));
              }
            : null,
        child: Container(
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .8),
          margin: EdgeInsets.only(top: tail ? 6 : 2),
          padding: (type == 'location' || type == 'image') ? const EdgeInsets.fromLTRB(4, 4, 4, 5) : const EdgeInsets.fromLTRB(9, 6, 9, 5),
          decoration: BoxDecoration(
            color: mine ? WaColors.mine : WaColors.other,
            borderRadius: BorderRadiusDirectional.only(
              topStart: (!mine && tail) ? Radius.zero : r,
              topEnd: (mine && tail) ? Radius.zero : r,
              bottomStart: r, bottomEnd: r,
            ),
            boxShadow: const [BoxShadow(color: Color(0x1A000000), blurRadius: 1, offset: Offset(0, 1))],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
            content,
            if (m.state == 'failed')
              const Padding(padding: EdgeInsets.only(top: 2), child: Text('لم تُرسل — اضغط لإعادة المحاولة', style: TextStyle(fontSize: 11, color: Colors.red))),
          ]),
        ),
      ),
    );
  }

  Widget _readOnlyBar(String? note) => Container(
        width: double.infinity,
        color: const Color(0xFFF0F2F5),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: SafeArea(top: false, child: Text(note ?? 'لا يمكن إرسال رسائل في هذه المحادثة.', textAlign: TextAlign.center, style: const TextStyle(color: WaColors.meta))),
      );

  Widget _composer() {
    final hasText = _text.text.trim().isNotEmpty;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24),
                  boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 1, offset: Offset(0, 1))]),
              child: _recording
                  ? Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      child: Row(children: [
                        const _BlinkDot(),
                        const SizedBox(width: 8),
                        Text(_mmss(_recSecs), style: const TextStyle(fontSize: 16, color: WaColors.text)),
                        const Spacer(),
                        Text(_cancelHint ? 'ارفع إصبعك للإلغاء' : '‹ اسحب للإلغاء',
                            style: TextStyle(color: _cancelHint ? Colors.red : WaColors.meta, fontSize: 14)),
                      ]),
                    )
                  : Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      const SizedBox(width: 18),
                      Expanded(
                        child: TextField(
                          controller: _text,
                          minLines: 1,
                          maxLines: 6,
                          textInputAction: TextInputAction.newline,
                          keyboardType: TextInputType.multiline,
                          // 22 px lines + 26 px around = 48 (less above: Arabic letters sit low in their line), the height of the icons and of the round button
                          style: const TextStyle(fontSize: 16, height: 22 / 16, color: WaColors.text),
                          strutStyle: const StrutStyle(fontSize: 16, height: 22 / 16, forceStrutHeight: true),
                          decoration: const InputDecoration(
                            hintText: 'اكتب رسالة',
                            hintStyle: TextStyle(fontSize: 16, height: 22 / 16, color: WaColors.meta),
                            border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
                            filled: false,
                            isDense: true,
                            contentPadding: EdgeInsets.only(top: 9, bottom: 17),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      _fieldIcon(Icons.attach_file_rounded, 'إرفاق', _pickAttachment, angle: 0.7),
                      if (!hasText) _fieldIcon(Icons.photo_camera_outlined, 'الكاميرا', () => _sendImage(ImageSource.camera)),
                      const SizedBox(width: 6),
                    ]),
            ),
          ),
          const SizedBox(width: 8),
          hasText
              ? _roundBtn(Icons.send_rounded, onTap: _sendText)
              : GestureDetector(
                  onLongPressStart: (_) => _startRec(),
                  onLongPressMoveUpdate: (d) {
                    final dx = d.offsetFromOrigin.dx.abs();
                    if ((dx > 70) != _cancelHint) setState(() => _cancelHint = dx > 70);
                  },
                  onLongPressEnd: (_) => _stopRec(send: !_cancelHint),
                  onLongPressCancel: () => _stopRec(send: false),
                  onTap: () => ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('اضغط مع الاستمرار للتسجيل، وارفع إصبعك للإرسال.'), duration: Duration(seconds: 2))),
                  child: AnimatedScale(
                    scale: _recording ? 1.35 : 1,
                    duration: const Duration(milliseconds: 150),
                    child: _roundBtn(Icons.mic_rounded, color: _recording ? const Color(0xFF00A884) : WaColors.bar),
                  ),
                ),
        ]),
      ),
    );
  }

  /// An icon inside the message box: centred on the text line, with room to tap.
  Widget _fieldIcon(IconData icon, String label, VoidCallback onTap, {double angle = 0}) => Semantics(
        button: true,
        label: label,
        child: InkResponse(
          onTap: onTap,
          radius: 20,
          child: SizedBox(width: 42, height: 48, child: Center(child: Transform.rotate(angle: angle, child: Icon(icon, color: WaColors.meta, size: 24)))),
        ),
      );

  Widget _roundBtn(IconData icon, {VoidCallback? onTap, Color color = WaColors.bar}) => Material(
        color: color,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(width: 48, height: 48, child: Icon(icon, color: Colors.white, size: 24)),
        ),
      );
}

class _BlinkDot extends StatefulWidget {
  const _BlinkDot();
  @override
  State<_BlinkDot> createState() => _BlinkDotState();
}

class _BlinkDotState extends State<_BlinkDot> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 700))..repeat(reverse: true);
  @override
  void dispose() { c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => FadeTransition(opacity: c, child: const Icon(Icons.mic, color: Colors.red, size: 22));
}

/// Map-like tile drawn locally (no map key needed); tap opens Google Maps.
class _MapPreview extends StatelessWidget {
  final double lat, lng, height;
  final double? width;
  const _MapPreview({required this.lat, required this.lng, required this.height, this.width});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width ?? double.infinity,
      height: height,
      child: Stack(fit: StackFit.expand, children: [
        CustomPaint(painter: _MapPainter()),
        const Center(child: Padding(padding: EdgeInsets.only(bottom: 22), child: Icon(Icons.location_on, color: Color(0xFFE53935), size: 44))),
        PositionedDirectional(
          start: 0, end: 0, bottom: 0,
          child: Container(
            color: Colors.white.withValues(alpha: .92),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(children: [
              const Icon(Icons.map_outlined, size: 16, color: WaColors.bar),
              const SizedBox(width: 6),
              const Expanded(child: Text('الموقع — اضغط للفتح في الخرائط', style: TextStyle(fontSize: 12.5, color: WaColors.text))),
              Text('${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}', textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 10.5, color: WaColors.meta)),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _MapPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    canvas.drawRect(Offset.zero & s, Paint()..color = const Color(0xFFE8F0E3));
    final park = Paint()..color = const Color(0xFFCDE6C0);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(s.width * .62, s.height * .08, s.width * .3, s.height * .3), const Radius.circular(8)), park);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(s.width * .05, s.height * .55, s.width * .22, s.height * .25), const Radius.circular(8)), park);
    final road = Paint()..color = Colors.white..strokeWidth = 7..style = PaintingStyle.stroke;
    final minor = Paint()..color = Colors.white..strokeWidth = 3..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(0, s.height * .45), Offset(s.width, s.height * .38), road);
    canvas.drawLine(Offset(s.width * .4, 0), Offset(s.width * .48, s.height), road);
    for (final f in [.15, .3, .7, .85]) {
      canvas.drawLine(Offset(s.width * f, 0), Offset(s.width * (f + .04), s.height), minor);
    }
    canvas.drawLine(Offset(0, s.height * .78), Offset(s.width, s.height * .72), minor);
    canvas.drawLine(Offset(0, s.height * .16), Offset(s.width, s.height * .12), minor);
    final water = Paint()..color = const Color(0xFFAADAFF);
    canvas.drawCircle(Offset(s.width * .9, s.height * .85), s.height * .22, water);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _VoiceNote extends StatefulWidget {
  final String? url;
  final String? localPath;
  final int seconds;
  final bool mine;
  const _VoiceNote({required this.url, required this.localPath, required this.seconds, required this.mine});
  @override
  State<_VoiceNote> createState() => _VoiceNoteState();
}

class _VoiceNoteState extends State<_VoiceNote> {
  AudioPlayer? _p;
  bool _playing = false;
  Duration _pos = Duration.zero;
  Duration? _dur;
  final List<StreamSubscription> _subs = [];

  @override
  void dispose() {
    for (final s in _subs) { s.cancel(); }
    _p?.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    try {
      if (_p == null) {
        final p = _p = AudioPlayer();
        _subs.add(p.onPositionChanged.listen((d) { if (mounted) setState(() => _pos = d); }));
        _subs.add(p.onDurationChanged.listen((d) { if (mounted) setState(() => _dur = d); }));
        _subs.add(p.onPlayerComplete.listen((_) { if (mounted) setState(() { _playing = false; _pos = Duration.zero; }); }));
        final src = (widget.url != null && widget.url!.isNotEmpty)
            ? UrlSource(widget.url!)
            : (widget.localPath != null ? DeviceFileSource(widget.localPath!) : null);
        if (src == null) return;
        setState(() => _playing = true);
        await p.play(src);
        return;
      }
      if (_playing) {
        await _p!.pause();
        setState(() => _playing = false);
      } else {
        await _p!.resume();
        setState(() => _playing = true);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _playing = false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذّر تشغيل الرسالة الصوتية.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = _dur ?? Duration(seconds: widget.seconds);
    final frac = total.inMilliseconds == 0 ? 0.0 : (_pos.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
    final shown = _playing || _pos > Duration.zero ? _pos.inSeconds : widget.seconds;
    return SizedBox(
      width: 210,
      child: Row(children: [
        CircleAvatar(
          radius: 19,
          backgroundColor: widget.mine ? const Color(0xFFB6E8AC) : const Color(0xFFDFE5E7),
          child: const Icon(Icons.person, color: Colors.white, size: 24),
        ),
        IconButton(
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
          icon: Icon(_playing ? Icons.pause : Icons.play_arrow, color: const Color(0xFF54656F), size: 30),
          onPressed: _toggle,
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(value: frac, minHeight: 3, backgroundColor: const Color(0xFFC5CDD1), color: WaColors.tick),
            ),
            const SizedBox(height: 4),
            Text(_mmss(shown), style: const TextStyle(fontSize: 11, color: WaColors.meta)),
          ]),
        ),
      ]),
    );
  }
}

class _ImageViewer extends StatelessWidget {
  final String? url;
  final String? local;
  const _ImageViewer({this.url, this.local});

  @override
  Widget build(BuildContext context) {
    final img = (url != null && url!.isNotEmpty) ? Image.network(url!) : (local != null ? Image.file(File(local!)) : const SizedBox());
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, elevation: 0),
      body: Center(child: InteractiveViewer(minScale: 1, maxScale: 5, child: img)),
    );
  }
}
