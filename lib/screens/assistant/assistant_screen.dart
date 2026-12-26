import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:provider/provider.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_colors.dart';
import '../../models/trip.dart';
import '../../services/api_client.dart';
import '../../services/assistant_service.dart';
import '../../services/payment_launcher.dart';
import '../../state/app_state.dart';
import '../../state/country_state.dart';
import '../../state/nav_state.dart';
import '../../utils/western_digits_formatter.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/instant_date_picker.dart';
import '../../widgets/trip_media_grid.dart';
import '../booking/trip_tracking_screen.dart';
import '../design/design_hub_screen.dart';
import '../more/contact_screen.dart';
import '../trip_detail/trip_detail_screen.dart';

const _ink = Color(0xFF2A1F0B);
const _line = Color(0xFFE7D7B1);
const _warn = Color(0xFF9A4B00);
const _ok = Color(0xFF1D6B3A);

/// Chat over the real trips (Arabic), same steps as omraway.com's assistant: search, questions,
/// and the whole booking inside the chat (day → persons → name and number → payment → confirm).
class AssistantScreen extends StatefulWidget {
  /// A suggestion tapped on the home page: asked as soon as the page opens.
  final Map<String, dynamic>? ask;
  const AssistantScreen({super.key, this.ask});

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _lastAsk = GlobalKey();

  bool _busy = false;
  String? _error;
  VoidCallback? _retry;
  DateTime? _oldFrom; // an opened old conversation: prices are from that day
  AssistantChat? _last;
  String? _opening; // the card whose trip is being loaded
  bool _booking = false; // the confirm button was pressed
  String? _bookError;

  final _name = TextEditingController();
  final _phone = TextEditingController();

  // The number is checked by a WhatsApp code before the booking is made (new and signed-out customers).
  Map<String, dynamic>? _codeFor; // the booking card waiting for the code
  bool _codeNew = false, _codeBusy = false;
  String? _codeError;
  int _codeWait = 0;
  Timer? _codeTimer;
  final _code = TextEditingController();

  final _speech = SpeechToText();
  bool _listening = false;
  int _voiceRun = 0; // the recording whose words may still go into the box
  final Set<String> _openCards = {}; // cards whose details are open
  Completer<void>? _heard; // completes when the phone gives the last words of a recording
  bool _closing = false; // send was tapped while talking: waiting for the last words
  String _typed = ''; // what was in the box before the microphone

  AssistantChat get _c => AssistantService.current;

  @override
  void initState() {
    super.initState();
    _loadLast();
    if (_c.items.isNotEmpty) _toEnd();
    final ask = widget.ask;
    if (ask != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_c.step == 0) _fresh(); // a new question, unless a booking is open in the chat
        _tapChip(ask);
      });
    }
  }

  @override
  void dispose() {
    _speech.cancel();
    _codeTimer?.cancel();
    _code.dispose();
    _input.dispose();
    _name.dispose();
    _phone.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadLast() async {
    final h = await AssistantService.history();
    if (mounted) setState(() => _last = h.isEmpty ? null : h.first);
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });

  /// The customer's last message goes to the top, so the answer is read from its start.
  void _toAsk() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final x = _lastAsk.currentContext;
        if (x != null) {
          Scrollable.ensureVisible(x,
              alignment: 0.02, duration: const Duration(milliseconds: 280), curve: Curves.easeOut);
        }
      });

  // ── talking ──

  Future<void> _send(String text, {Map<String, dynamic>? patch, bool again = false}) async {
    text = text.trim();
    if (_busy || _booking || text.isEmpty) return;
    if (_listening) _stopMic();
    _voiceRun++; // words that arrive after sending do not come back into the box
    _heard = null;
    final chat = _c;
    // the name and number step is never written to the phone's saved conversations
    final private = chat.step == 2 || (patch?['bk'] is Map && patch!['bk']['do'] == 'me');
    setState(() {
      _busy = true;
      _error = null;
      _retry = null;
      _oldFrom = null;
      _bookError = null;
      _dropCode();
      if (!again) {
        chat.dropSteps();
        chat.items.add({'u': text, if (private) 'p': 1});
      }
      chat.chips = [];
      if (chat.title.isEmpty && !private) chat.title = text;
    });
    _toAsk();
    try {
      final r = await AssistantService.send(context.read<AppState>(),
          text: text, patch: patch, state: chat.state);
      final blocks = AssistantChat.maps(r['blocks']);
      chat.state = Map<String, dynamic>.from(r['state'] as Map? ?? {});
      chat.summary = AssistantChat.maps(r['summary']);
      chat.chips = AssistantChat.maps(r['chips']);
      chat.step = r['step'] is num ? (r['step'] as num).toInt() : 0;
      chat.items.addAll([for (final b in blocks) {'b': b}]);
      for (final b in blocks) {
        if (b['t'] == 'form') {
          _name.text = '${b['name'] ?? ''}';
          _phone.text = '${b['phone'] ?? ''}';
        }
      }
      if (chat.summary.isNotEmpty) {
        chat.lastSummary = chat.summary;
        chat.title = chat.summary.take(4).map((s) => '${s['label']}').join('، ');
      }
      AssistantService.save(chat);
      if (!mounted) return;
      setState(() => _busy = false);
      _toAsk();
      for (final b in blocks) {
        if (b['t'] == 'book' && b['go'] == true) {
          b['go'] = false;
          _confirm(b); // the customer wrote «نعم»
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is ApiException
            ? switch (e.statusCode) {
                429 => 'أرسلت رسائل كثيرة بسرعة. انتظر دقيقة ثم حاول.',
                404 => 'المساعد غير متاح الآن. استخدم البحث العادي.',
                _ => 'حصل خطأ. حاول مرة ثانية.',
              }
            : 'تعذّر الاتصال. تأكد من الإنترنت ثم حاول مرة ثانية.';
        _retry = () => _send(text, patch: patch, again: true);
      });
      _toEnd();
    }
  }

  Future<void> _submit() async {
    if (_busy || _booking || _closing || _input.text.trim().isEmpty) return;
    final heard = _heard;
    if (heard != null && !heard.isCompleted) {
      // sent while talking: take the last words first, so the message is complete
      setState(() => _closing = true);
      if (_listening) _stopMic();
      await heard.future.timeout(const Duration(milliseconds: 1500), onTimeout: () {});
      if (!mounted) return;
      setState(() => _closing = false);
      if (_busy || _booking) return;
    }
    _voiceRun++;
    _heard = null;
    final t = _input.text;
    _input.clear();
    _focus.unfocus();
    final digits = WesternDigitsFormatter()
        .formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: t))
        .text
        .trim();
    if (_codeFor != null && RegExp(r'^\d{4}$').hasMatch(digits)) {
      _code.text = digits; // the code written in the chat box
      _verifyCode();
      return;
    }
    _send(t);
  }

  void _tapChip(Map<String, dynamic> c) {
    final p = c['patch'];
    if (p is Map) {
      _send('${c['label']}', patch: Map<String, dynamic>.from(p));
    } else if (c['url'] is String) {
      _openLink(c);
    } else {
      _send('${c['send'] ?? c['label']}');
    }
  }

  void _fresh() {
    if (_busy || _booking) return;
    AssistantService.current = AssistantChat();
    setState(() {
      _dropCode();
      _error = null;
      _retry = null;
      _oldFrom = null;
    });
    _loadLast();
  }

  void _openChat(AssistantChat h) {
    if (_busy || _booking) return;
    final to = (h.state['date'] is Map) ? (h.state['date'] as Map)['to'] : null;
    final today = DateTime.now().toIso8601String().substring(0, 10);
    if (to is String && to.compareTo(today) < 0) {
      h.state.remove('date');
      h.summary.removeWhere((s) => s['key'] == 'date');
    }
    final shown = h.state['shown'];
    if (h.state['city'] != null || (shown is List && shown.isNotEmpty)) {
      h.chips = [
        {'label': 'حدّث الرحلات والأسعار', 'patch': {'intent': 'go'}}
      ];
    }
    AssistantService.current = h;
    setState(() {
      _dropCode();
      _error = null;
      _retry = null;
      _oldFrom = h.at;
    });
    _toEnd();
  }

  // ── opening the app's own pages ──

  /// The trip's own page, on the customer's day and room, with [total] as the chat shows it.
  Future<void> _details(Map<String, dynamic> bk, String key, String total) async {
    if (_opening != null) return;
    setState(() => _opening = key);
    final api = await context.read<AppState>().fetchTripDetail((bk['id'] as num).toInt(), leg: bk['leg'] as String?);
    if (!mounted) return;
    setState(() => _opening = null);
    if (api == null) {
      showAppToast(context, '⚠️ تعذّر فتح الرحلة. حاول مرة ثانية.');
      return;
    }
    final d = _c.state['date'], beds = bk['beds'];
    // the nearest day shown on a card is not the customer's choice
    final chosen = bk['date_ok'] == true || d is Map && d['flex'] != true;
    var t = api.toTrip(day: DateTime.tryParse('${bk['date']}'));
    final persons = _c.state['persons'];
    if (bk['private'] == true || bk['private'] == 1) {
      t = t.withRoom(RoomOption(persons is num ? persons.toInt() : 1, total));
    }
    for (final o in t.bedOptions) {
      if (beds is num && o.beds == beds.toInt()) t = t.withBeds(o);
    }
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) =>
            TripDetailScreen(trip: t, initialDate: chosen ? bk['date'] as String? : null)));
  }

  // ── booking ──

  /// Creates the booking with the app's own request, then payment, then its tracking page.
  Future<void> _confirm(Map<String, dynamic> b) async {
    if (_busy || _booking || b['done'] != null) return;
    final d = Map<String, dynamic>.from(b['data'] as Map);
    final chat = _c;
    setState(() {
      _booking = true;
      _bookError = null;
    });
    void stop([String? error]) {
      if (mounted) {
        setState(() {
          _booking = false;
          _bookError = error;
        });
      }
    }

    final app = context.read<AppState>();
    if (!app.isLoggedIn) return _askCode(b);
    final r = await app.createBooking(
          tripId: (d['trip_id'] as num).toInt(),
          personsCount: (d['persons_count'] as num).toInt(),
          countryCode: CountryState.selected.value?.code ?? '${d['country_code'] ?? 'SA'}',
          tripDateId: '${d['trip_date_id']}',
          contactName: '${d['contact_name']}',
          contactPhone: '${d['contact_phone']}',
          notes: '${d['notes'] ?? ''}',
          privateRoom: d['private_room'] == true,
          rooms: (d['rooms'] as num?)?.toInt(),
          payAtBus: d['pay_method'] == 'on_bus',
          leg: d['leg'] as String?,
          beds: (d['beds'] as num?)?.toInt(),
          shownTotal: d['shown_total'] as num?,
        );
    if (r.unauthorized && mounted) return _askCode(b);
    final id = r.bookingId;
    if (id == null) return stop(r.error ?? 'لم يكتمل الحجز. حاول مرة ثانية.');

    final pay = r.paymentOption == 'full' || r.paymentOption == 'commission';
    b['done'] = 'تم تسجيل حجزك${r.ref == null ? '' : ' رقم ${r.ref}'}.';
    b['ref'] = r.ref;
    chat.ref = r.ref ?? '';
    b['booking_id'] = id;
    b.remove('data');
    chat.state.remove('bk');
    chat.step = 0;
    chat.chips = [];
    AssistantService.save(chat);
    if (!mounted) return;
    setState(() {});
    bool? paid;
    if (pay) {
      final p = await choosePayment(context, id);
      if (!mounted) return;
      if (p?.paymentUrl != null) {
        paid = await launchPayment(context, p!.paymentUrl!, bookingId: id);
        if (!mounted) return;
        if (paid == true) showAppToast(context, '✅ تم الدفع بنجاح');
        if (paid == false) showAppToast(context, '⚠️ لم يكتمل الدفع. حجزك محفوظ، وتقدر تدفع من صفحة الحجز.');
      } else if (p?.error != null) {
        showAppToast(context, '⚠️ ${p!.error}');
      }
    }
    stop();
    if (mounted) _track(id, paid: paid == true, fresh: true);
  }

  // ── the code that proves the number ──

  void _dropCode() {
    _codeTimer?.cancel();
    _codeFor = null;
    _codeError = null;
    _codeBusy = false;
    _code.clear();
  }

  void _countDown() {
    _codeTimer?.cancel();
    _codeWait = 60;
    _codeTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _codeWait--);
      if (_codeWait <= 0) t.cancel();
    });
  }

  /// Sends the code to the number in [b]; a number seen for the first time gets its account with it.
  Future<void> _askCode(Map<String, dynamic> b) async {
    final app = context.read<AppState>(), d = b['data'] as Map;
    final phone = '${d['contact_phone']}';
    final r = await app.sendLoginOtp(phone);
    var error = r.error;
    if (r.notRegistered) error = await app.sendRegisterOtp(name: '${d['contact_name']}', phone: phone);
    if (!mounted) return;
    setState(() {
      _booking = false;
      _bookError = error;
      if (error == null) {
        _code.clear();
        _codeError = null;
        _codeFor = b;
        _codeNew = r.notRegistered;
        _countDown();
      }
    });
    _toEnd();
  }

  Future<void> _verifyCode() async {
    final b = _codeFor, code = _code.text.trim();
    if (b == null || _codeBusy || code.length != 4) return;
    setState(() {
      _codeBusy = true;
      _codeError = null;
    });
    final app = context.read<AppState>(), d = b['data'] as Map;
    final phone = '${d['contact_phone']}';
    final error = _codeNew
        ? await app.verifyRegisterOtp(name: '${d['contact_name']}', phone: phone, code: code)
        : await app.verifyLoginOtp(phone, code);
    if (!mounted || _codeFor != b) return;
    if (error != null) {
      setState(() {
        _codeBusy = false;
        _codeError = error;
        _code.clear();
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(_dropCode);
    _confirm(b);
  }

  Future<void> _resendCode() async {
    final d = _codeFor!['data'] as Map;
    setState(() {
      _codeError = null;
      _countDown();
    });
    final e = await context
        .read<AppState>()
        .resendOtp('${d['contact_phone']}', type: _codeNew ? 'register' : 'login');
    if (!mounted) return;
    if (e != null) {
      setState(() => _codeError = e);
    } else {
      showAppToast(context, 'أرسلنا لك رمزًا جديدًا.');
    }
  }

  List<Widget> _codeBox(Map<String, dynamic> b) => [
        const Text('اكتب رمز التأكيد',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.text)),
        const SizedBox(height: 4),
        Text.rich(
            TextSpan(text: 'أرسلنا 4 أرقام على واتساب ', children: [
              TextSpan(
                  text: '\u2066${(b['data'] as Map)['contact_phone']}\u2069',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              const TextSpan(text: ' لنتأكد أن الرقم صحيح.'),
            ]),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, height: 1.7, color: AppColors.muted)),
        const SizedBox(height: 11),
        Center(
          child: SizedBox(
            width: 190,
            child: TextField(
              controller: _code,
              enabled: !_codeBusy,
              autofocus: true,
              maxLength: 4,
              textAlign: TextAlign.center,
              textDirection: TextDirection.ltr,
              keyboardType: TextInputType.number,
              autofillHints: const [AutofillHints.oneTimeCode],
              inputFormatters: [WesternDigitsFormatter(), FilteringTextInputFormatter.digitsOnly],
              onChanged: (v) {
                if (v.length == 4) _verifyCode();
              },
              style: const TextStyle(
                  fontFamily: 'Roboto', fontSize: 26, letterSpacing: 12, fontWeight: FontWeight.w700),
              decoration: InputDecoration(
                counterText: '',
                filled: true,
                fillColor: AppColors.bg,
                contentPadding: const EdgeInsets.symmetric(vertical: 11),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: _line)),
                focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: AppColors.brand, width: 1.5)),
              ),
            ),
          ),
        ),
        if (_codeError != null)
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Text(_codeError!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 14, height: 1.6, fontWeight: FontWeight.w700, color: Color(0xFFB42318))),
          ),
        const SizedBox(height: 7),
        if (_codeBusy)
          const Center(
              child: SizedBox(
                  width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: _ink)))
        else if (_codeWait > 0)
          Text('إعادة الإرسال بعد $_codeWait ثانية',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13.5, height: 1.6, color: AppColors.muted))
        else
          TextButton(
              onPressed: _resendCode,
              child: const Text('أرسل الرمز مرة ثانية',
                  style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.brandDark))),
        Text(
            'يكتمل الحجز بعد كتابة الرمز.${_codeNew ? ' وبكتابته توافق على شروط الاستخدام وسياسة الخصوصية.' : ''}',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, height: 1.6, color: AppColors.muted)),
      ];

  void _track(int id, {bool paid = false, bool fresh = false}) {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => TripTrackingScreen(bookingId: id, justBooked: fresh, justPaid: paid)));
  }

  // ── microphone ──

  Future<void> _mic() async {
    if (_listening) return _stopMic();
    if (_busy || _booking || _closing) return;
    _focus.unfocus();
    bool ready;
    try {
      ready = await _speech.initialize(
        onStatus: (s) {
          if (s == 'done') _allHeard();
          if (mounted && _listening && (s == 'done' || s == 'notListening')) {
            setState(() => _listening = false);
          }
        },
        onError: (e) {
          _allHeard();
          if (!mounted) return;
          final was = _listening;
          setState(() => _listening = false);
          if (was && _input.text.trim() == _typed) {
            showAppToast(context, 'لم أسمعك جيدًا. اضغط المايك وتكلم مرة ثانية.');
          }
        },
      );
    } catch (_) {
      ready = false;
    }
    if (!mounted) return;
    if (!ready) {
      showAppToast(context,
          '⚠️ المايك غير متاح. اسمح للتطبيق باستخدام المايك والتعرف على الكلام من إعدادات الجوال.');
      return;
    }
    // the phone's own Arabic when Saudi Arabic is not installed
    var lang = 'ar-SA';
    try {
      final ids = [for (final l in await _speech.locales()) l.localeId];
      final ar = ids.where((l) => l.toLowerCase().startsWith('ar')).toList();
      if (ar.isNotEmpty) {
        lang = ar.firstWhere((l) => l.toUpperCase().endsWith('SA'), orElse: () => ar.first);
      }
    } catch (_) {}
    if (!mounted) return;
    _typed = _input.text.trim();
    final run = ++_voiceRun;
    _heard = Completer<void>();
    setState(() => _listening = true);
    try {
      await _speech.listen(
        onResult: (r) {
          if (!mounted || run != _voiceRun || !_listening && !_closing && !r.finalResult) return;
          final t = [if (_typed.isNotEmpty) _typed, r.recognizedWords].join(' ');
          _input.value =
              TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
          if (r.finalResult) _allHeard();
        },
        listenOptions: SpeechListenOptions(
            localeId: lang,
            partialResults: true,
            cancelOnError: true,
            listenFor: const Duration(seconds: 40),
            pauseFor: const Duration(seconds: 4)),
      );
    } catch (_) {
      _allHeard();
      if (mounted) setState(() => _listening = false);
    }
  }

  void _allHeard() {
    final h = _heard;
    if (h != null && !h.isCompleted) h.complete();
  }

  void _stopMic() {
    _speech.stop();
    setState(() => _listening = false);
  }

  Future<void> _openLink(Map<String, dynamic> b) async {
    final nav = Navigator.of(context);
    switch (b['go']) {
      case 'design':
        nav.push(MaterialPageRoute(builder: (_) => const DesignHubScreen()));
      case 'contact':
        nav.push(MaterialPageRoute(builder: (_) => const ContactScreen()));
      case 'search':
        nav.popUntil((r) => r.isFirst);
        NavState.openSearch();
      default:
        final u = Uri.tryParse('${b['url'] ?? ''}');
        if (u != null && u.hasScheme) {
          await launchUrl(u, mode: LaunchMode.inAppBrowserView);
        }
    }
  }

  // ── page ──

  @override
  Widget build(BuildContext context) {
    final start = AssistantService.start.value;
    final empty = _c.items.isEmpty;
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Column(children: [
          _header(),
          if (_c.step > 0) _steps() else if (_c.summary.isNotEmpty) _summary(),
          Expanded(
            child: SingleChildScrollView(
              controller: _scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(14, 16, 14, 18),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: empty ? _hello(start) : _talk(),
                  ),
                ),
              ),
            ),
          ),
          _bar(start),
        ]),
      ),
    );
  }

  Widget _header() => Container(
        height: 58,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        color: _ink,
        child: Row(children: [
          IconButton(
              tooltip: 'رجوع',
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const FaIcon(FontAwesomeIcons.arrowRight, size: 17, color: Colors.white)),
          const Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('رفيق',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 16, height: 1.35, fontWeight: FontWeight.w800, color: Colors.white)),
                Text('مساعد عمرة واي الذكي',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, height: 1.35, color: Color(0xFFE6C66F))),
              ],
            ),
          ),
          IconButton(
              tooltip: 'محادثاتي السابقة',
              onPressed: _busy ? null : _showHistory,
              icon: const FaIcon(FontAwesomeIcons.clockRotateLeft, size: 17, color: Colors.white)),
          IconButton(
              tooltip: 'محادثة جديدة',
              onPressed: _busy || _c.items.isEmpty ? null : _fresh,
              icon: FaIcon(FontAwesomeIcons.plus,
                  size: 18,
                  color: _c.items.isEmpty ? Colors.white38 : Colors.white)),
        ]),
      );

  /// Where the open booking stands.
  Widget _steps() {
    const names = ['الرحلة', 'بياناتك', 'المبلغ', 'التأكيد والدفع'];
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var i = 1; i <= names.length; i++)
          Expanded(
            child: Semantics(
              selected: i == _c.step,
              child: Column(children: [
                Container(
                    height: 4,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                        color: i <= _c.step ? AppColors.brand : AppColors.border,
                        borderRadius: BorderRadius.circular(4))),
                const SizedBox(height: 4),
                Text(names[i - 1],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        fontWeight: i == _c.step ? FontWeight.w800 : FontWeight.w500,
                        color: i <= _c.step ? _ink : AppColors.muted)),
              ]),
            ),
          ),
      ]),
    );
  }

  /// What was understood; tapping ✕ drops that condition and searches again.
  Widget _summary() => Container(
        height: 52,
        decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(bottom: BorderSide(color: AppColors.border))),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          itemCount: _c.summary.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) {
            final s = _c.summary[i];
            return Semantics(
              button: true,
              label: 'احذف شرط ${s['label']}',
              child: Material(
                color: AppColors.brandSoft,
                shape: const StadiumBorder(side: BorderSide(color: AppColors.brandLight)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _busy
                      ? null
                      : () => _send('بدون: ${s['label']}', patch: {
                            'unset': ['${s['key']}'],
                            'intent': 'go'
                          }),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    child: Row(children: [
                      Text('${s['label']}',
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w700, color: _ink)),
                      const SizedBox(width: 8),
                      const FaIcon(FontAwesomeIcons.xmark, size: 11, color: AppColors.brandDark),
                    ]),
                  ),
                ),
              ),
            );
          },
        ),
      );

  List<Widget> _hello(AssistantStart? s) => [
        const SizedBox(height: 14),
        Text(s?.welcome ?? 'اكتب طلبك بكلامك العادي، وأنا ألقى لك الرحلة المناسبة.',
            style: const TextStyle(
                fontSize: 23, height: 1.5, fontWeight: FontWeight.w900, color: _ink)),
        const SizedBox(height: 8),
        if (s != null)
          Text(s.example,
              style: const TextStyle(fontSize: 14, height: 1.7, color: AppColors.muted)),
        const SizedBox(height: 18),
        if (_last != null) ...[
          _box(
            onTap: () => _openChat(_last!),
            child: Row(children: [
              const FaIcon(FontAwesomeIcons.clockRotateLeft, size: 15, color: AppColors.brand),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('أكمل آخر محادثة',
                      style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  Text(_last!.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.text)),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 14),
        ],
        _chips(s?.starters ?? const []),
      ];

  List<Widget> _talk() {
    final lastU = _c.items.lastIndexWhere((i) => i['u'] != null);
    return [
      for (var i = 0; i < _c.items.length; i++)
        Padding(
          key: i == lastU ? _lastAsk : null,
          padding: const EdgeInsets.only(bottom: 12),
          child: _c.items[i]['u'] != null
              ? _mine('${_c.items[i]['u']}')
              : _block(_c.items[i]['b'] as Map<String, dynamic>, i) /* the block itself, not a copy: a finished booking is marked on it */,
        ),
      if (_busy)
        _bubble(const _Dots()),
      if (_error != null)
        _box(
          child: Row(children: [
            Expanded(
                child: Text(_error!,
                    style: const TextStyle(fontSize: 14, height: 1.6, color: _warn))),
            if (_retry != null) _button('أعد المحاولة', _retry!),
          ]),
        ),
      if (_oldFrom != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
              'الأسعار والمواعيد هنا من وقت المحادثة (${_day(_oldFrom!)})، وقد تكون تغيّرت.',
              style: const TextStyle(fontSize: 13, height: 1.6, color: _warn)),
        ),
      if (!_busy) _chips(_c.chips),
    ];
  }

  Widget _mine(String t) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 460),
          margin: const EdgeInsetsDirectional.only(end: 40),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
          decoration: const BoxDecoration(
              color: _ink,
              borderRadius: BorderRadiusDirectional.only(
                  topStart: Radius.circular(5),
                  topEnd: Radius.circular(18),
                  bottomStart: Radius.circular(18),
                  bottomEnd: Radius.circular(18))),
          child: Text(t, style: const TextStyle(fontSize: 16, height: 1.6, color: Colors.white)),
        ),
      );

  Widget _bubble(Widget child) => Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Container(
          margin: const EdgeInsetsDirectional.only(start: 24),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
          decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: AppColors.border),
              borderRadius: const BorderRadiusDirectional.only(
                  topStart: Radius.circular(18),
                  topEnd: Radius.circular(18),
                  bottomStart: Radius.circular(18),
                  bottomEnd: Radius.circular(5))),
          child: child,
        ),
      );

  Widget _box({required Widget child, VoidCallback? onTap}) => Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18), side: const BorderSide(color: _line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
            onTap: onTap, child: Padding(padding: const EdgeInsets.all(14), child: child)),
      );

  Widget _button(String label, VoidCallback? onTap, {bool main = true, bool loading = false}) =>
      SizedBox(
        height: 44,
        child: Material(
          color: Colors.transparent,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(13),
              side: BorderSide(color: main ? Colors.transparent : AppColors.brandLight)),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: BoxDecoration(
                color: main ? null : Colors.white,
                gradient: main ? AppColors.vipGradient : null),
            child: InkWell(
              onTap: loading ? null : onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Center(
                  widthFactor: 1,
                  child: loading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2.2, color: _ink))
                      : Text(label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w800, color: _ink)),
                ),
              ),
            ),
          ),
        ),
      );

  Widget _chips(List<Map<String, dynamic>> list) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final c in list)
            Material(
              color: Colors.white,
              shape: const StadiumBorder(side: BorderSide(color: _line)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: _busy ? null : () => _tapChip(c),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
                    child: Text('${c['label']}',
                        style: const TextStyle(
                            fontSize: 14.5,
                            height: 1.7,
                            fontWeight: FontWeight.w700,
                            color: _ink)),
                  ),
                ),
              ),
            ),
        ],
      );

  Widget _block(Map<String, dynamic> b, int at) {
    switch (b['t']) {
      case 'text':
        return _bubble(Text('${b['text']}',
            style: const TextStyle(fontSize: 16, height: 1.7, color: AppColors.text)));
      case 'room':
        return _roomBox(b);
      case 'trips':
        return Column(children: [
          for (final (i, c) in AssistantChat.maps(b['items']).indexed)
            Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 12), child: _card(c, '$at-$i')),
        ]);
      case 'media':
        final items = AssistantChat.maps(b['items']);
        return TripMediaGrid(
            images: [for (final x in items) '${x['l']}'],
            thumbs: [for (final x in items) '${x['s']}'],
            videos: [for (final v in (b['videos'] as List? ?? const [])) '$v'],
            poster: items.isEmpty ? null : '${items.first['s']}');
      case 'tip':
        return _box(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${b['text']}',
                style: const TextStyle(fontSize: 14, height: 1.7, color: AppColors.text)),
            const SizedBox(height: 10),
            _button(
                '${b['label']}',
                _busy || b['patch'] is! Map
                    ? null
                    : () => _send('${b['label']}',
                        patch: Map<String, dynamic>.from(b['patch'] as Map)),
                main: false),
          ]),
        );
      case 'link':
        return Align(
            alignment: AlignmentDirectional.centerStart,
            child: _button('${b['label']}', () => _openLink(b)));
      case 'when':
        return _whenBox(b);
      case 'form':
        return _formBox();
      case 'pay':
        return _payBox(b);
      case 'book':
        return _bookBox(b);
      case 'compare':
        return _compare(b);
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _card(Map<String, dynamic> c, String key) {
    final bk = Map<String, dynamic>.from(c['bk'] as Map);
    List<String> list(String k) => [for (final x in (c[k] as List? ?? const [])) '$x'];
    final time = c['time'], back = c['back'], tier = c['tier'];
    final diffs = list('diffs'), ok = list('ok');
    // the short line on the card; the rest opens with «التفاصيل»
    final line = c['line'] is String ? '${c['line']}' : list('feat').join(' · ');
    final more = list('more'), open = _openCards.contains(key);
    const small = TextStyle(fontSize: 13.5, height: 1.6, color: AppColors.muted);
    return Container(
      decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: _line),
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
                color: const Color(0xFF785A1E).withValues(alpha: 0.07),
                blurRadius: 14,
                offset: const Offset(0, 5))
          ]),
      padding: const EdgeInsets.all(13),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (c['img'] is String) ...[
            GestureDetector(
              onTap: _busy || (c['pics'] as num? ?? 0) == 0
                  ? null
                  : () => _send('صور رحلة ${c['company']}', patch: {'photos': c['id']}),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Stack(children: [
                  CachedNetworkImage(
                      imageUrl: c['img'] as String,
                      width: 80,
                      height: 80,
                      fit: BoxFit.cover,
                      placeholder: (_, __) => const ColoredBox(color: AppColors.brandSoft),
                      errorWidget: (_, __, ___) => const ColoredBox(
                          color: AppColors.brandSoft,
                          child: Center(
                              child: FaIcon(FontAwesomeIcons.kaaba,
                                  size: 24, color: AppColors.brandLight)))),
                  if ((c['pics'] as num? ?? 0) > 0)
                    Positioned(
                      left: 5,
                      right: 5,
                      bottom: 5,
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                            color: const Color(0xB82A1F0B),
                            borderRadius: BorderRadius.circular(8)),
                        child: Text((c['pics'] as num) > 1 ? 'الصور ${c['pics']}' : 'الصورة',
                            style: const TextStyle(
                                fontSize: 12.5, height: 1.7, color: Colors.white)),
                      ),
                    ),
                ]),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (c['badge'] is String)
                Container(
                  margin: const EdgeInsets.only(bottom: 5),
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 1),
                  decoration: BoxDecoration(
                      gradient: AppColors.vipGradient, borderRadius: BorderRadius.circular(8)),
                  child: Text('${c['badge']}',
                      style: const TextStyle(
                          fontSize: 11.5, height: 1.7, fontWeight: FontWeight.w800, color: _ink)),
                ),
              Text('${c['company']}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 16.5, height: 1.45, fontWeight: FontWeight.w800, color: AppColors.text)),
              Text(
                  [
                    '${c['date']}',
                    if (time != null) '${c['leg'] == 'return' ? 'التحرك من مكة ' : ''}$time',
                  ].join(' · '),
                  style: const TextStyle(
                      fontSize: 14.5, height: 1.6, fontWeight: FontWeight.w700, color: AppColors.text)),
              if (line.isNotEmpty) Text(line, style: small),
            ]),
          ),
        ]),
        if (diffs.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 9),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(
                color: const Color(0xFFFFF4E5), borderRadius: BorderRadius.circular(11)),
            child: Text(diffs.join('\n'),
                style: const TextStyle(fontSize: 14, height: 1.6, color: _warn)),
          ),
        const Padding(
            padding: EdgeInsets.symmetric(vertical: 10), child: Divider(height: 1, color: _line)),
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('${c['total']} ${c['cur']}',
                    style: const TextStyle(
                        fontSize: 21, height: 1.35, fontWeight: FontWeight.w900, color: _ink)),
              ),
              Text('${c['persons']}${c['per'] == null ? '' : '، حوالي ${c['per']} للشخص'}',
                  style: small),
            ]),
          ),
          const SizedBox(width: 8),
          _button('التفاصيل',
              () => setState(() => open ? _openCards.remove(key) : _openCards.add(key)),
              main: false),
          const SizedBox(width: 8),
          _button('احجز', () => _send('احجز مع ${c['company']}', patch: {'bk': bk})),
        ]),
        if (open) ...[
          const Padding(
              padding: EdgeInsets.symmetric(vertical: 10), child: Divider(height: 1, color: _line)),
          Text('${c['title']}',
              style: const TextStyle(
                  fontSize: 14.5, height: 1.6, fontWeight: FontWeight.w800, color: AppColors.text)),
          Text('من ${c['from']}${tier == null ? '' : ' · الفئة: $tier'}', style: small),
          if (more.isNotEmpty)
            Text(more.map((f) => f.replaceAll(' ', '\u00A0')).join('  ·  '), style: small),
          if (back != null) Text('العودة من مكة $back', style: small),
          if (ok.isNotEmpty)
            Text('يناسب طلبك: ${ok.join('، ')}',
                style: const TextStyle(fontSize: 14, height: 1.6, color: _ok)),
          if (c['deposit'] is String)
            Text('${c['deposit']}',
                style: const TextStyle(fontSize: 14, height: 1.6, color: _ok)),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _button('البرنامج والصور كاملة',
                () => _details(bk, 'd$key', '${c['total']} ${c['cur']}'),
                main: false, loading: _opening == 'd$key'),
          ),
        ],
      ]),
    );
  }

  /// Shared or private room: the same trips again at the other price.
  Widget _roomBox(Map<String, dynamic> b) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: _line),
            borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          for (final i in AssistantChat.maps(b['items']))
            Expanded(
              child: Semantics(
                button: true,
                selected: i['on'] == true,
                child: Material(
                  color: i['on'] == true ? AppColors.brandLight : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _busy || i['on'] == true || i['patch'] is! Map
                        ? null
                        : () => _send('${i['label']}', patch: _patchOf(i)),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 46),
                      child: Center(
                        child: Text('${i['label']}',
                            style: TextStyle(
                                fontSize: 15,
                                height: 1.6,
                                fontWeight: FontWeight.w800,
                                color: i['on'] == true ? _ink : AppColors.muted)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );

  // ── booking steps ──

  /// Two equal columns.
  Widget _pairs(List<Widget> list) => Column(children: [
        for (var i = 0; i < list.length; i += 2)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 9),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: list[i]),
                const SizedBox(width: 9),
                Expanded(child: i + 1 < list.length ? list[i + 1] : const SizedBox.shrink()),
              ]),
            ),
          ),
      ]);

  Map<String, dynamic> _patchOf(Map<String, dynamic> i) =>
      Map<String, dynamic>.from(i['patch'] as Map);

  Widget _whenBox(Map<String, dynamic> b) => _box(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _pairs([
            for (final i in AssistantChat.maps(b['items']))
              _button('${i['label']}', () => _send('${i['label']}', patch: _patchOf(i)), main: false),
          ]),
          const SizedBox(height: 9),
          _button('اختر يومًا آخر', () async {
            final min = DateTime.tryParse('${b['min']}') ?? DateTime.now();
            final d = await showInstantDatePicker(
                context: context,
                firstDate: min,
                lastDate: min.add(const Duration(days: 365)),
                title: 'يوم السفر');
            if (d == null || !mounted) return;
            String two(int n) => '$n'.padLeft(2, '0');
            _send('السفر يوم ${two(d.day)}/${two(d.month)}/${d.year}', patch: {
              'bk': {'do': 'date', 'v': '${d.year}-${two(d.month)}-${two(d.day)}'}
            });
          }),
        ]),
      );

  Widget _formBox() {
    void next() {
      final n = _name.text.trim(), p = _phone.text.trim();
      if (n.isEmpty || p.isEmpty) {
        showAppToast(context, '⚠️ اكتب الاسم ورقم الواتساب.');
        return;
      }
      _focus.unfocus();
      FocusScope.of(context).unfocus();
      _send('$n، $p', patch: {
        'bk': {'do': 'me', 'name': n, 'phone': p}
      });
    }

    Widget field(String label, TextEditingController c, String hint, {bool phone = false}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 11),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label,
                style: const TextStyle(
                    fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.text)),
            const SizedBox(height: 5),
            TextField(
              controller: c,
              keyboardType: phone ? TextInputType.phone : TextInputType.name,
              inputFormatters: phone ? [WesternDigitsFormatter()] : null,
              autofillHints: [phone ? AutofillHints.telephoneNumber : AutofillHints.name],
              textDirection: phone ? TextDirection.ltr : null,
              textInputAction: phone ? TextInputAction.done : TextInputAction.next,
              onSubmitted: phone ? (_) => next() : null,
              style: const TextStyle(fontSize: 15),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: const TextStyle(fontSize: 14, color: Color(0xFFA8A29A)),
                filled: true,
                fillColor: AppColors.bg,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(13),
                    borderSide: const BorderSide(color: _line)),
                focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(13),
                    borderSide: const BorderSide(color: AppColors.brand, width: 1.5)),
              ),
            ),
          ]),
        );

    return _box(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        field('الاسم الأول والعائلة', _name, 'محمد العتيبي'),
        field('رقم جوال عليه واتساب', _phone, '0551234567', phone: true),
        _button('متابعة', next),
      ]),
    );
  }

  Widget _payBox(Map<String, dynamic> b) => _pairs([
        for (final i in AssistantChat.maps(b['items']))
          Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: AppColors.brand, width: 1.5)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _send('${i['label']} (${i['amount']})', patch: _patchOf(i)),
              child: Padding(
                padding: const EdgeInsets.all(13),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(color: _ink, shape: BoxShape.circle),
                    child: Text('${i['n']}',
                        style: const TextStyle(
                            fontSize: 13, height: 1.2, fontWeight: FontWeight.w800, color: Colors.white)),
                  ),
                  const SizedBox(height: 7),
                  Text('${i['label']}',
                      style: const TextStyle(
                          fontSize: 14.5, height: 1.5, fontWeight: FontWeight.w800, color: AppColors.text)),
                  Text('${i['amount']}',
                      style: const TextStyle(
                          fontSize: 16, height: 1.6, fontWeight: FontWeight.w900, color: AppColors.brandDark)),
                  Text('${i['note']}',
                      style: const TextStyle(fontSize: 12.5, height: 1.6, color: AppColors.muted)),
                ]),
              ),
            ),
          ),
      ]);

  Widget _bookBox(Map<String, dynamic> b) {
    final done = b['done'] != null, id = b['booking_id'];
    return _box(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final r in (b['rows'] as List? ?? const []))
          if (r is List && r.length > 1)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: AppColors.border))),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${r[0]}',
                    style: const TextStyle(fontSize: 13.5, height: 1.6, color: AppColors.muted)),
                const SizedBox(width: 14),
                Expanded(
                  child: Text('${r[1]}',
                      textAlign: TextAlign.left, // the number is left to right, the rest is not
                      textDirection: '${r[1]}'.startsWith('+') ? TextDirection.ltr : null,
                      style: const TextStyle(
                          fontSize: 14, height: 1.6, fontWeight: FontWeight.w700, color: AppColors.text)),
                ),
              ]),
            ),
        const SizedBox(height: 13),
        if (done) ...[
          Text('${b['done']}',
              style: const TextStyle(
                  fontSize: 14.5, height: 1.6, fontWeight: FontWeight.w800, color: _ok)),
          if (id is num) ...[
            const SizedBox(height: 10),
            _button('تابع حجزك', () => _track(id.toInt())),
          ],
        ] else if (identical(b, _codeFor))
          ..._codeBox(b)
        else ...[
          if (_c.state['bk'] is Map) ...[
            _button(
                'تفاصيل الرحلة',
                () => _details(
                    Map<String, dynamic>.from(_c.state['bk'] as Map),
                    'book',
                    [
                      for (final r in b['rows'] as List)
                        if (r is List && r[0] == 'الإجمالي') '${r[1]}'
                    ].join()),
                main: false,
                loading: _opening == 'book'),
            const SizedBox(height: 9),
          ],
          _button('${b['label']}', () => _confirm(b), loading: _booking),
          const SizedBox(height: 7),
          Text('${b['note']}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, height: 1.6, color: AppColors.muted)),
          if (_bookError != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_bookError!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 13.5, height: 1.6, fontWeight: FontWeight.w700, color: Color(0xFFB42318))),
            ),
        ],
      ]),
    );
  }

  Widget _compare(Map<String, dynamic> b) {
    final head = [for (final h in (b['head'] as List? ?? const [])) '$h'];
    final rows = AssistantChat.maps(b['rows']);
    Widget cell(String t, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        child: Text(t,
            style: TextStyle(
                fontSize: 13,
                height: 1.5,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
                color: AppColors.text)));
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: _line),
          borderRadius: BorderRadius.circular(18)),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          columnWidths: {
            0: const FixedColumnWidth(96),
            for (var i = 1; i <= head.length; i++) i: const FixedColumnWidth(128),
          },
          border: const TableBorder(horizontalInside: BorderSide(color: AppColors.border)),
          children: [
            TableRow(
                decoration: const BoxDecoration(color: AppColors.brandSoft),
                children: [cell(''), for (final h in head) cell(h, bold: true)]),
            for (final r in rows)
              TableRow(children: [
                cell('${r['label']}', bold: true),
                for (var i = 0; i < head.length; i++)
                  cell(i < (r['v'] as List).length ? '${(r['v'] as List)[i] ?? ''}' : ''),
              ]),
          ],
        ),
      ),
    );
  }

  /// One box with the microphone, the text and the send button on one line, as on the site.
  Widget _bar(AssistantStart? s) {
    Widget square({required String label, required VoidCallback? onTap, required Widget icon,
            Gradient? gradient, Color? color}) =>
        Semantics(
          button: true,
          label: label,
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: Ink(
              width: 44,
              height: 44,
              decoration: BoxDecoration(gradient: gradient, color: color),
              child: InkWell(onTap: onTap, child: Center(child: icon)),
            ),
          ),
        );
    return Container(
      color: AppColors.bg,
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      child: Center(
        heightFactor: 1,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 640),
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: AppColors.brand, width: 1.5),
              borderRadius: BorderRadius.circular(22)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            square(
                label: _listening ? 'أوقف التسجيل' : 'تكلّم بدل الكتابة',
                onTap: _mic,
                color: _listening ? const Color(0xFFB42318) : null,
                icon: FaIcon(_listening ? FontAwesomeIcons.stop : FontAwesomeIcons.microphone,
                    size: 17, color: _listening ? Colors.white : _ink)),
            Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Center(
                  heightFactor: 1,
                  child: TextField(
                    controller: _input,
                    focusNode: _focus,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 500,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _submit(),
                    style: const TextStyle(fontSize: 15, height: 1.5, color: AppColors.text),
                    decoration: InputDecoration(
                      counterText: '',
                      isCollapsed: true,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                      hintText: _listening
                          ? 'أسمعك الآن، تكلّم…'
                          : (_c.items.isEmpty ? (s?.hint ?? 'اكتب طلبك') : 'اكتب رسالتك'),
                      hintMaxLines: 1,
                      hintStyle: const TextStyle(fontSize: 14.5, height: 1.5, color: AppColors.muted),
                    ),
                  ),
                ),
              ),
            ),
            Opacity(
              opacity: _busy || _booking ? 0.45 : 1,
              child: square(
                  label: 'إرسال',
                  onTap: _busy || _booking ? null : _submit,
                  gradient: AppColors.vipGradient,
                  icon: const FaIcon(FontAwesomeIcons.arrowUp, size: 17, color: _ink)),
            ),
          ]),
        ),
      ),
    );
  }

  // ── saved conversations ──

  static String _day(DateTime d) {
    final n = DateTime.now();
    final days = DateTime(n.year, n.month, n.day).difference(DateTime(d.year, d.month, d.day)).inDays;
    return switch (days) {
      <= 0 => 'اليوم',
      1 => 'أمس',
      2 => 'قبل يومين',
      <= 10 => 'قبل $days أيام',
      _ => 'قبل $days يومًا',
    };
  }

  Future<void> _showHistory() async {
    var list = await AssistantService.history();
    if (!mounted) return;
    var sure = false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.bg,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheet) => StatefulBuilder(builder: (sheet, redraw) {
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.75),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(18, 10, 6, 4),
                child: Row(children: [
                  const Expanded(
                      child: Text('محادثاتي السابقة',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
                  IconButton(
                      tooltip: 'إغلاق',
                      onPressed: () => Navigator.pop(sheet),
                      icon: const FaIcon(FontAwesomeIcons.xmark, size: 17)),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
                child: SizedBox(
                  width: double.infinity,
                  child: _button('محادثة جديدة', () {
                    Navigator.pop(sheet);
                    _fresh();
                    _focus.requestFocus();
                  }),
                ),
              ),
              Flexible(
                child: list.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(28),
                        child: Text('لا توجد محادثات محفوظة بعد.',
                            style: TextStyle(color: AppColors.muted)))
                    : ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                        itemCount: list.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final h = list[i];
                          return Material(
                            color: Colors.white,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                                side: BorderSide(
                                    color: h.id == _c.id ? AppColors.brand : AppColors.border)),
                            clipBehavior: Clip.antiAlias,
                            child: ListTile(
                              contentPadding: const EdgeInsetsDirectional.only(start: 14, end: 2),
                              title: Text(h.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 14, height: 1.5, fontWeight: FontWeight.w700)),
                              subtitle: Text.rich(
                                  TextSpan(text: _day(h.at), children: [
                                    if (h.ref.isNotEmpty)
                                      TextSpan(
                                          text: '  ·  تم الحجز ${h.ref}',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w800, color: _ok)),
                                  ]),
                                  style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                              onTap: () {
                                Navigator.pop(sheet);
                                if (h.id != _c.id) _openChat(h);
                              },
                              trailing: IconButton(
                                tooltip: 'حذف المحادثة',
                                icon: const FaIcon(FontAwesomeIcons.trashCan,
                                    size: 15, color: AppColors.muted),
                                onPressed: () async {
                                  await AssistantService.remove(h.id);
                                  if (h.id == _c.id) _fresh();
                                  list = [...list]..remove(h);
                                  if (sheet.mounted) redraw(() {});
                                },
                              ),
                            ),
                          );
                        }),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
                child: Column(children: [
                  const Text('محفوظة على هذا الجهاز فقط لمدة 30 يومًا، وبدون اسمك ورقمك.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  if (list.isNotEmpty)
                    TextButton(
                      onPressed: () async {
                        if (!sure) {
                          redraw(() => sure = true);
                          return;
                        }
                        await AssistantService.removeAll();
                        _fresh();
                        if (sheet.mounted) Navigator.pop(sheet);
                      },
                      child: Text(
                          sure ? 'اضغط مرة ثانية لتأكيد حذف الكل' : 'حذف كل المحادثات',
                          style: const TextStyle(color: Color(0xFFB42318))),
                    ),
                ]),
              ),
            ]),
          ),
        );
      }),
    );
    _loadLast();
  }
}

/// «…» while the assistant is looking.
class _Dots extends StatefulWidget {
  const _Dots();
  @override
  State<_Dots> createState() => _DotsState();
}

class _DotsState extends State<_Dots> with SingleTickerProviderStateMixin {
  late final _a =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'جاري البحث',
        child: AnimatedBuilder(
          animation: _a,
          builder: (_, __) => Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < 3; i++)
              Container(
                width: 7,
                height: 7,
                margin: const EdgeInsets.symmetric(horizontal: 2.5, vertical: 6),
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.brand
                        .withValues(alpha: (_a.value * 3).floor() == i ? 1 : 0.3)),
              ),
          ]),
        ),
      );
}
