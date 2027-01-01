import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/bus_times.dart';
import '../../core/theme/app_colors.dart';
import '../../l10n/translations.dart';
import '../../utils/ramadan_season.dart';
import '../../models/api_trip.dart';
import '../../models/trip.dart';
import '../../state/app_state.dart';
import '../../state/country_state.dart';
import '../../state/locale_state.dart';
import '../../utils/western_digits_formatter.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/country_picker_sheet.dart';
import '../../services/chat_backend.dart';
import '../../services/payment_launcher.dart';
import '../auth/login_sheet.dart';
import 'trip_tracking_screen.dart';
import '../../widgets/instant_date_picker.dart';
import '../../widgets/bed_type_picker.dart';
import '../../widgets/room_badge.dart';
import '../../widgets/trip_media_grid.dart';

const _monthShort = [
  '',
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

/// Mirrors the website's own `/trip/{type}/{id}/book` page exactly: one
/// single scrollable form (personal info, persons count, traveler
/// documents, departure date, notes, one submit button) — not a multi-step
/// wizard. The website itself never shows the customer's derived payment
/// plan (full/commission/unconfirmed) before they submit either — that's
/// resolved entirely server-side at booking-creation time — so this form
/// doesn't preview it, matching that exactly.
class BookingSheet extends StatefulWidget {
  final Trip trip;

  /// A date already picked on the search page (`Y-m-d`) — mirrors the
  /// website carrying its date-strip search's `?date=` into the booking
  /// form. Pre-selects that date once the trip's real bookable dates load,
  /// same as the site does, instead of making the customer pick it again.
  final String? initialDate;
  const BookingSheet({super.key, required this.trip, this.initialDate});

  @override
  State<BookingSheet> createState() => _BookingSheetState();
}

class _BookingSheetState extends State<BookingSheet> {
  /// A departure date is required for every trip — mirrors the website's
  /// `Departure Date *` field exactly (see `HasTripHelpers`/`BookingController`
  /// on the backend).
  bool _datesLoading = true;
  List<ApiTripDate> _dates = [];
  bool _datesAreComputed = false;
  bool get _needsDateChoice => _dates.length > 1;

  int _adults = 1;
  int _children = 0;
  ApiTripDate? _selectedDate;
  final _notesCtrl = TextEditingController();
  // 2026-11-12: name + WhatsApp at booking (required); travelers' names and
  // documents are entered after payment on the tracking screen.
  final _nameCtrl = TextEditingController();
  final _waCtrl = TextEditingController();
  List<String> _images = const [];
  List<String> _videos = const [];
  bool _submitting = false;
  String? _error;

  /// Private room (2+ persons only): the server prices it at the trip's
  /// family price for that group size. Default is a shared room, priced at
  /// the per-person price × persons.
  bool _privateRoom = false;
  double? _privateRoomTotal; // server quote while _privateRoom is on
  bool _quoteLoading = false;
  int _quoteSeq = 0;

  /// Extra rooms: the company's flat price per extra room (null = the trip
  /// doesn't offer it). The base price covers one room → at most persons−1.
  double? _extraRoomPrice;

  /// One person alone in a private room (company price; null = not offered).
  double? _singleRoomPrice;
  int _extraRooms = 0;
  int get _maxExtraRooms => _personsCount > 1 ? _personsCount - 1 : 0;
  /// Extra rooms only for 3+ persons who chose a private room (hidden otherwise).
  // rooms-20261204: replaced by the room count below (server ignores extra rooms when `rooms` is sent).
  bool get _extraRoomsOffered => false;

  /// rooms-20261204: number of private rooms; null = server default (fewest rooms).
  int? _rooms;
  int _minRooms = 1;
  int? _quotedRooms;
  String? _roomsText;
  bool get _roomsOffered => _privateRoomApplies && _personsCount > 1;
  int get _roomsShown => _rooms ?? _quotedRooms ?? _minRooms;
  int get _effExtraRooms => _extraRoomsOffered ? _extraRooms : 0;
  double get _extraRoomsCost =>
      (_extraRoomPrice ?? 0) > 0 ? _effExtraRooms * _extraRoomPrice! : 0;

  /// "الدفع عند الباص" — only when the admin enabled it for this trip's
  /// company (same rule as the website's booking form).
  bool _payAtBusAvailable = false;

  /// 2026-11-28: deposit % paid now for «الدفع عند الباص», and the admin WhatsApp switch.
  double _busDeposit = 0;
  bool _waBooking = true;
  bool _chatBooking = false; // chat-booking-20261230

  /// 2026-12-28: no online payment in Egypt now — the booking is a request and the office contacts the pilgrim.
  late bool _onlinePayment = !_egp;
  bool get _egp => RegExp('EGP|جنيه').hasMatch(widget.trip.price);

  /// The number typed here, for the login sheet (so it is not typed twice).
  String? get _loginPhone {
    final d = _waCtrl.text.replaceAll(RegExp(r'[^0-9+]'), '');
    if (d.startsWith('+')) return d;
    if (RegExp(r'^0?1[0125]\d{8}$').hasMatch(d)) return '+20${d.replaceFirst(RegExp(r'^0'), '')}';
    if (RegExp(r'^0?5\d{8}$').hasMatch(d)) return '+966${d.replaceFirst(RegExp(r'^0'), '')}';
    return null;
  }
  bool _payAtBus = false;

  /// 2026-12-23: the customer tapped a payment option (keeps their choice on reload).
  bool _payMethodTouched = false;

  /// The deposit option is the main one: listed first and preselected.
  bool _depositFirst = false;
  bool _showNotes = false;

  /// Site WhatsApp number (the server sends it back with the booking).
  static const _waNumber = '966552920858';

  int get _personsCount => _adults + (_showChildren ? _children : 0);

  /// Children counter only outside Saudi Arabia.
  bool get _showChildren =>
      CountryState.selected.value?.code.toUpperCase() != 'SA';
  // 2026-12-25: a bus seat has no room; a trip sold by room type has the type list instead.
  bool get _privateRoomOffered =>
      widget.trip.oneWayLeg == null &&
      _bedOptions.isEmpty &&
      (_personsCount > 1 || _singleRoomPrice != null);

  /// Room types (price per person) and the chosen one; starts with the card's type.
  late List<BedOption> _bedOptions = widget.trip.bedOptions;
  late int? _beds = widget.trip.beds;
  BedOption? get _bed {
    for (final o in _bedOptions) {
      if (o.beds == _beds) return o;
    }
    return _bedOptions.isEmpty ? null : _bedOptions.first;
  }

  /// The trip as the server knows it: its normal price and its Ramadan periods.
  ApiTrip? _detail;
  String? get _day => _selectedDate?.departureDate;
  SeasonPrice? get _season => _bed == null ? _detail?.seasonOn(_day) : null;

  /// "<amount> <currency>" for one person in the chosen room type / bus seat, on the chosen day.
  String get _priceText {
    if (_bed != null) return _bed!.price;
    final d = _detail;
    // A card opened from a Ramadan day carries that day's price; the chosen day decides here.
    if (d == null || d.seasonPrices.isEmpty) return widget.trip.price;
    return '${NumberFormat('#,##0', 'en').format(_season?.price ?? d.price)} ${d.currency}';
  }

  void _pickDate(ApiTripDate? d) {
    setState(() => _selectedDate = d);
    if (_privateRoomApplies && (_detail?.seasonPrices.isNotEmpty ?? false)) _refreshPrivateRoomQuote();
  }

  /// Total on screen, sent with the booking (the server refuses a Ramadan price the customer did not see).
  num? get _shownTotal {
    if (_privateRoomApplies) return _privateRoomTotal == null ? null : _privateRoomTotal! + _extraRoomsCost;
    final p = double.tryParse(_priceText.replaceAll(RegExp(r'[^0-9.]'), ''));
    return p == null ? null : p * _personsCount + _extraRoomsCost;
  }

  /// Round-trip seats: the bus back from Makkah, "2027-01-09 21:00".
  List<int> _backDays = const [];
  List<String> _backTimes = const [];
  String? _returnSlot;
  bool get _needsReturn =>
      widget.trip.oneWayLeg == 'round' && _backDays.isNotEmpty && _backTimes.isNotEmpty;

  static String _iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Buses back in the 30 days after the chosen departure (never before the pilgrim's own bus).
  List<String> get _returnSlots {
    final go = DateTime.tryParse(_selectedDate?.departureDate ?? '');
    if (!_needsReturn || go == null) return const [];
    final times = [..._backTimes]..sort();
    final leaves = '${_iso(go)} ${widget.trip.departureTimes.isEmpty ? '00:00' : widget.trip.departureTimes.first}';
    return [
      for (var i = 0; i <= 30; i++)
        if (_backDays.contains(DateTime(go.year, go.month, go.day + i).weekday % 7))
          for (final t in times)
            if ('${_iso(DateTime(go.year, go.month, go.day + i))} $t'.compareTo(leaves) > 0)
              '${_iso(DateTime(go.year, go.month, go.day + i))} $t',
    ];
  }

  String? get _chosenReturn => _returnSlots.contains(_returnSlot) ? _returnSlot : null;

  /// Before the price on the small trip card: the days, or the bus time of a seat.
  String get _cardLead {
    final t = widget.trip;
    if (t.oneWayLeg == null) return '${tr(t.days)} ${tr('trip.days.unit')} · ';
    final times = t.oneWayLeg == 'return' ? t.returnTimes : t.departureTimes;
    return times.isEmpty
        ? ''
        : '${BusTimes.label(times, ar: LocaleState.locale.value.languageCode == 'ar')} · ';
  }

  String _slotText(String s) {
    final lang = LocaleState.locale.value.languageCode;
    return '${DateFormat('EEEE d MMMM', lang).format(DateTime.parse(s.substring(0, 10)))} · ${BusTimes.label([s.substring(11)], ar: lang == 'ar')}';
  }
  bool get _privateRoomApplies => _privateRoom && _privateRoomOffered;

  void _onPersonsChanged() {
    if (!_privateRoomOffered) _privateRoom = false;
    if (_extraRooms > _maxExtraRooms) _extraRooms = _maxExtraRooms;
    if (!_extraRoomsOffered) _extraRooms = 0;
    _rooms = null; // persons changed -> back to the fewest rooms
    // Called from inside a setState callback — defer the quote refresh
    // (which calls setState itself) until after this frame's update.
    Future.microtask(_refreshPrivateRoomQuote);
  }

  /// Asks the server for the authoritative private-room total so the app
  /// always shows exactly what the booking will be charged.
  Future<void> _refreshPrivateRoomQuote() async {
    final tripId = widget.trip.apiId;
    if (!_privateRoomApplies || tripId == null) {
      setState(() {
        _privateRoomTotal = null;
        _quoteLoading = false;
      });
      return;
    }
    final seq = ++_quoteSeq;
    setState(() => _quoteLoading = true);
    final quote = await context.read<AppState>().getBookingQuote(
          tripId: tripId,
          personsCount: _personsCount,
          countryCode: CountryState.selected.value?.code ?? 'SA',
          privateRoom: true,
          rooms: _personsCount > 1 ? _rooms : null,
          leg: widget.trip.oneWayLeg,
          date: _day,
        );
    if (!mounted || seq != _quoteSeq) return;
    setState(() {
      _quoteLoading = false;
      _privateRoomTotal = quote?.totalPrice;
      _minRooms = quote?.minRooms ?? 1;
      _quotedRooms = quote?.rooms;
      _roomsText = quote?.roomsText;
      if (_rooms != null && quote?.rooms != null) _rooms = quote!.rooms;
    });
  }

  @override
  void initState() {
    super.initState();
    // Private-room card (2026-11-27): start with its size and the room ticked;
    // the customer can still change both.
    final roomPersons = widget.trip.roomPersons;
    if (roomPersons != null && roomPersons > 0) {
      _adults = roomPersons;
      _privateRoom = true;
    }
    _prefillContact();
    _loadDates();
  }

  /// Always fetches the trip's bookable dates itself (rather than relying
  /// on whatever a given entry point happened to already have loaded) so
  /// every path into this screen — trip detail, company profile, trip
  /// list, the umrah tab — behaves identically, matching the website where
  /// the booking page is the single source of truth for date requirements.
  Future<void> _loadDates() async {
    final tripId = widget.trip.apiId;
    if (tripId == null) {
      setState(() => _datesLoading = false);
      return;
    }
    if (!_datesLoading) setState(() => _datesLoading = true);
    final state = context.read<AppState>();
    // One silent retry — a dropped request on mobile data shouldn't leave
    // the customer without dates.
    var detail = await state.fetchTripDetail(tripId,
        leg: widget.trip.oneWayLeg, part: widget.trip.legPart);
    detail ??= await state.fetchTripDetail(tripId,
        leg: widget.trip.oneWayLeg, part: widget.trip.legPart);
    if (!mounted) return;
    setState(() {
      _dates = detail?.dates ?? [];
      // Dates couldn't load, but the customer already picked one on the
      // search page: keep that date (the booking API accepts a raw Y-m-d).
      if (_dates.isEmpty && widget.initialDate != null) {
        _dates = [
          ApiTripDate(
              id: widget.initialDate!, departureDate: widget.initialDate!)
        ];
      }
      _datesAreComputed = detail?.datesAreComputed ?? false;
      _extraRoomPrice =
          (detail?.extraRoomPrice ?? 0) > 0 ? detail!.extraRoomPrice : null;
      if (detail != null) {
        _detail = detail;
        _bedOptions = detail.bedCards;
        if (!_bedOptions.any((o) => o.beds == _beds)) _beds = detail.ownBeds;
        _backDays = detail.returnChoiceDays;
        _backTimes = detail.returnChoiceTimes;
      }
      _singleRoomPrice =
          (detail?.privateRoomPrice ?? 0) > 0 ? detail!.privateRoomPrice : null;
      _payAtBusAvailable = detail?.payAtBus ?? false;
      _busDeposit = detail?.payAtBusDeposit ?? 0;
      _waBooking = detail?.whatsappBooking ?? true;
      _chatBooking = detail?.chatBooking ?? false;
      _onlinePayment = detail?.onlinePayment ?? _onlinePayment;
      _images = (detail?.images ?? const <String>[])
          .where((u) => u.isNotEmpty)
          .toList();
      _videos = detail?.videos ?? const [];
      // 2026-12-23: Saudi trips with a deposit start on «ادفع عند الباص» (same as the website).
      _depositFirst = detail?.payAtBusDefault ?? false;
      if (!_payMethodTouched) _payAtBus = _depositFirst;
      if (!_onlinePayment) _payAtBusAvailable = false;
      if (!_payAtBusAvailable) _payAtBus = false;
      _datesLoading = false;
      if (_privateRoom) Future.microtask(_refreshPrivateRoomQuote);
      if (_dates.length == 1) {
        _selectedDate = _dates.first;
      } else if (widget.initialDate != null && _selectedDate == null) {
        for (final d in _dates) {
          if (d.departureDate == widget.initialDate) {
            _selectedDate = d;
            break;
          }
        }
      }
    });
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    _nameCtrl.dispose();
    _waCtrl.dispose();
    super.dispose();
  }

  /// Name + WhatsApp start from the account (editable). An account whose
  /// "name" is just its phone number starts with an empty name.
  void _prefillContact() {
    final app = context.read<AppState>();
    final phone = (app.userPhone ?? '').trim();
    var name = app.userName.trim();
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.isNotEmpty && name.replaceAll(RegExp(r'\D'), '') == digits) {
      name = '';
    }
    if (_nameCtrl.text.isEmpty) _nameCtrl.text = name;
    if (_waCtrl.text.isEmpty) _waCtrl.text = phone;
  }

  bool get _contactValid =>
      _nameCtrl.text.trim().isNotEmpty &&
      _waCtrl.text.replaceAll(RegExp(r'\D'), '').length >= 8;

  Future<void> _submit({bool viaWhatsapp = false, bool viaChat = false}) async {
    if (_submitting) return;

    if (_datesLoading) return;
    if (_dates.isEmpty) {
      showAppToast(context, '⚠️ ${tr('booking.dateRoom.loadError')}');
      return;
    }
    if (_needsDateChoice && _selectedDate == null) {
      showAppToast(context, '⚠️ ${tr('booking.validation.selectDate')}');
      return;
    }
    if (_needsReturn && _chosenReturn == null) {
      showAppToast(
          context,
          LocaleState.locale.value.languageCode == 'ar'
              ? '⚠️ اختر موعد العودة من مكة'
              : '⚠️ Choose your bus back from Makkah');
      return;
    }
    if (!_contactValid) {
      final isAr = LocaleState.locale.value.languageCode == 'ar';
      final msg = _nameCtrl.text.trim().isEmpty
          ? (isAr ? 'يرجى كتابة الاسم' : 'Please enter your name')
          : (isAr ? 'يرجى كتابة رقم الواتساب' : 'Please enter your WhatsApp number');
      showAppToast(context, '⚠️ $msg');
      return;
    }

    var country = CountryState.selected.value;
    if (country == null) {
      await openCountryPickerSheet(context);
      if (!mounted) return;
      country = CountryState.selected.value;
      if (country == null) return;
    }

    final tripId = widget.trip.apiId;
    if (tripId == null) return;

    // Guests log in from here and the booking continues with the same form.
    if (!context.read<AppState>().isLoggedIn) {
      setState(() => _error = null);
      await openLoginSheet(context, toSearch: false, phone: _loginPhone, name: _nameCtrl.text.trim());
      if (!mounted || !context.read<AppState>().isLoggedIn) return;
      _prefillContact();
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    final result = await context.read<AppState>().createBooking(
          tripId: tripId,
          personsCount: _personsCount,
          countryCode: country.code,
          contactName: _nameCtrl.text.trim(),
          contactPhone: _waCtrl.text.trim(),
          tripDateId: _selectedDate?.id ?? '',
          notes: _notesCtrl.text.trim(),
          privateRoom: _privateRoomApplies,
          extraRooms: _effExtraRooms,
          rooms: _roomsOffered ? _roomsShown : null,
          payAtBus: _payAtBusAvailable && _payAtBus,
          viaWhatsapp: viaWhatsapp,
          viaChat: viaChat,
          leg: widget.trip.oneWayLeg,
          part: widget.trip.legPart,
          returnSlot: _chosenReturn,
          beds: _bed?.beds,
          shownTotal: _shownTotal,
        );
    if (!mounted) return;
    if (result.unauthorized) {
      setState(() => _submitting = false);
      await openLoginSheet(context, toSearch: false, phone: _loginPhone, name: _nameCtrl.text.trim());
      if (mounted && context.read<AppState>().isLoggedIn) {
        await _submit(viaWhatsapp: viaWhatsapp, viaChat: viaChat);
      }
      return;
    }
    if (result.error != null) {
      setState(() {
        _submitting = false;
        _error = result.error;
      });
      if (_season != null) _loadDates(); // the office may have changed this day's price meanwhile
      return;
    }

    // Only 'full'/'commission' bookings carry a real NeoLeap card charge —
    // 'unconfirmed' (no online payment configured for this country) just
    // stays a plain booking request, same as before this payment flow existed.
    final bookingId = result.bookingId;

    // chat-booking-20261230: the request is saved and its chat opens (office + customer service);
    // tracking stays underneath, so «back» lands on the booking.
    if (viaChat && bookingId != null) {
      setState(() => _submitting = false);
      final nav = Navigator.of(context);
      final chat = bookingChatRoute(context.read<AppState>().api, bookingId);
      _openTracking(bookingId);
      nav.push(chat);
      return;
    }

    // WhatsApp booking: saved as a real booking (no gateway) — open the
    // chat with every detail, then land on tracking like the website does.
    if (viaWhatsapp) {
      final opened = await _openWhatsApp(result);
      if (!mounted) return;
      setState(() => _submitting = false);
      if (!opened) {
        showAppToast(context, '⚠️ ${tr('booking.whatsapp.openError')}');
      }
      if (bookingId != null) {
        _openTracking(bookingId);
      } else {
        Navigator.of(context).pop();
      }
      return;
    }

    final payable =
        result.paymentOption == 'full' || result.paymentOption == 'commission';

    if (bookingId != null && payable) {
      await _startPayment(bookingId);
      return;
    }

    setState(() => _submitting = false);
    if (bookingId != null) {
      _openTracking(bookingId);
    } else {
      Navigator.of(context).pop();
      showAppToast(context, '✅ ${tr('booking.success.requestSent')}');
    }
  }

  /// Same message as the website's WhatsApp button (booking.blade.php).
  String _whatsAppMessage(BookingCreateResult result) {
    final isAr = LocaleState.locale.value.languageCode == 'ar';
    final app = context.read<AppState>();
    final d = _selectedDate != null
        ? DateTime.tryParse(_selectedDate!.departureDate)
        : null;
    final dateText = d != null
        ? '${d.day} ${_monthShort[d.month]} ${d.year}'
        : (_selectedDate?.departureDate ?? '');
    final lines = <String>[
      '🕋 ${isAr ? 'طلب حجز عمرة' : 'Umrah booking request'}${result.ref != null ? ' — ${result.ref}' : ''}',
      '${isAr ? 'الرحلة: ' : 'Trip: '}${widget.trip.title}',
      if (_bed != null) '🛏️ ${_bed!.label}',
      '${isAr ? 'تاريخ الانطلاق: ' : 'Departure: '}$dateText${widget.trip.legPart != null && widget.trip.departureTimes.isNotEmpty ? ' · ${BusTimes.label(widget.trip.departureTimes, ar: isAr)}' : ''}',
      if (_chosenReturn != null)
        '${isAr ? 'العودة من مكة: ' : 'Back from Makkah: '}${_slotText(_chosenReturn!)}',
    ];
    var p = '${isAr ? 'عدد الأفراد: ' : 'Persons: '}$_personsCount';
    if (_privateRoomApplies) {
      p += _roomsOffered && _roomsText != null
          ? ' ($_roomsText)'
          : (isAr ? ' (غرفة خاصة)' : ' (private room)');
    }
    if (_effExtraRooms > 0) {
      p += isAr
          ? ' + $_extraRooms غرفة إضافية'
          : ' + $_extraRooms extra room(s)';
    }
    lines.add(p);
    final customer = [
      _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : app.userName,
      _waCtrl.text.trim().isNotEmpty ? _waCtrl.text.trim() : (app.userPhone ?? '')
    ]
        .where((v) => v.trim().isNotEmpty)
        .join(' — ');
    if (customer.isNotEmpty) {
      lines.add('${isAr ? 'العميل: ' : 'Customer: '}$customer');
    }
    if (_payAtBusAvailable && _payAtBus) {
      lines.add(
          '${isAr ? 'طريقة الدفع: ' : 'Payment: '}${isAr ? 'الدفع عند الباص' : 'Pay at the bus'}');
    }
    final total = _totalText();
    if (total.isNotEmpty) lines.add('${isAr ? 'الإجمالي: ' : 'Total: '}$total');
    final notes = _notesCtrl.text.trim();
    if (notes.isNotEmpty) lines.add('${isAr ? 'ملاحظات: ' : 'Notes: '}$notes');
    if (result.tripUrl != null) lines.add(result.tripUrl!);
    return lines.join('\n');
  }

  Future<bool> _openWhatsApp(BookingCreateResult result) async {
    final number =
        (result.whatsappNumber ?? _waNumber).replaceAll(RegExp(r'\D'), '');
    final uri = Uri.parse(
        'https://wa.me/$number?text=${Uri.encodeComponent(_whatsAppMessage(result))}');
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  /// Every successful booking lands on "تتبع الرحلة" — replacing this form,
  /// so back from tracking returns to the trip, not to a spent form.
  void _openTracking(int bookingId, {bool paid = false}) {
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => TripTrackingScreen(
          bookingId: bookingId, justBooked: true, justPaid: paid),
    ));
  }

  /// Starts payment for [bookingId] via `launchPayment` (Paymob native SDK,
  /// WebView fallback). The booking itself
  /// already exists as 'pending' regardless of the outcome here — a
  /// failed/cancelled payment does not lose the booking request, it just
  /// leaves it unpaid (matching how `PaymentController::initiate` is safe
  /// to retry for the same booking).
  Future<void> _startPayment(int bookingId) async {
    final paymentResult = await choosePayment(context, bookingId);
    if (!mounted) return;

    if (paymentResult == null) {
      // Closed the chooser: the booking exists, tracking offers payment again.
      setState(() => _submitting = false);
      _openTracking(bookingId);
      return;
    }

    if (paymentResult.paymentUrl == null) {
      setState(() => _submitting = false);
      showAppToast(context,
          '⚠️ ${paymentResult.error ?? tr('booking.payment.startError')}');
      // The booking exists (unpaid) — tracking shows its "ادفع الآن" step.
      _openTracking(bookingId);
      return;
    }

    setState(() => _submitting = false);
    final paid = await launchPayment(context, paymentResult.paymentUrl!,
        bookingId: bookingId);
    if (!mounted) return;

    if (paid == true) {
      showAppToast(context, '✅ ${tr('booking.payment.success')}');
    } else if (paid == false) {
      showAppToast(context, '⚠️ ${tr('booking.payment.failed')}');
    }
    _openTracking(bookingId, paid: paid == true);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.text,
        elevation: 0,
        title: Text(tr('booking.step.confirm'),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
      ),
      // The confirm button sits in the body (not bottomNavigationBar) so it
      // rides up above the keyboard instead of being hidden under it — on
      // iOS the number pad has no "done" key, so it was impossible to reach.
      // Tapping outside a field or dragging the form also closes the keyboard.
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => FocusScope.of(context).unfocus(),
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _tripMiniCard(),
                    const SizedBox(height: 14),
                    _sectionCard(
                      icon: FontAwesomeIcons.solidUser,
                      title: tr('booking.personal.title'),
                      child: _personalInfoRows(app),
                    ),
                    const SizedBox(height: 14),
                    if (_bedOptions.length > 1) ...[
                      _sectionCard(
                        icon: FontAwesomeIcons.bed,
                        title: LocaleState.locale.value.languageCode == 'ar'
                            ? 'نوع الغرفة'
                            : 'Room type',
                        child: BedTypePicker(
                          options: _bedOptions,
                          selected: _bed?.beds,
                          onPick: (o) => setState(() => _beds = o.beds),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    _sectionCard(
                      icon: FontAwesomeIcons.users,
                      title: tr('booking.step.travelers'),
                      child: Column(children: [
                        // Inside Saudi Arabia there is no children split (same as
                        // the website): one "number of people" counter only.
                        _counterRow(
                            _showChildren
                                ? tr('booking.travelers.adultsLabel')
                                : tr('orders.field.people_count'),
                            _showChildren
                                ? tr('booking.travelers.adultsHint')
                                : '',
                            _adults,
                            (v) => setState(() {
                                  _adults = v;
                                  _onPersonsChanged();
                                }),
                            min: 1),
                        if (_showChildren)
                          _counterRow(
                              tr('booking.travelers.childrenLabel'),
                              tr('booking.travelers.childrenHint'),
                              _children,
                              (v) => setState(() {
                                    _children = v;
                                    _onPersonsChanged();
                                  })),
                        if (_privateRoomOffered) _privateRoomRow(),
                        if (_roomsOffered)
                          _counterRow(
                              tr('booking.rooms.label'),
                              _roomsText ?? '',
                              _roomsShown,
                              (v) => setState(() {
                                    _rooms = v.clamp(_minRooms, _personsCount);
                                    Future.microtask(_refreshPrivateRoomQuote);
                                  }),
                              min: _minRooms),
                        if (_extraRoomsOffered)
                          _counterRow(
                              tr('booking.travelers.extraRoomsLabel'),
                              '${tr('booking.travelers.extraRoomsHint')} +${NumberFormat('#,##0', 'en').format(_extraRoomPrice)}',
                              _extraRooms,
                              (v) => setState(() =>
                                  _extraRooms = v.clamp(0, _maxExtraRooms))),
                      ]),
                    ),
                    const SizedBox(height: 14),
                    _sectionCard(
                      icon: FontAwesomeIcons.calendarDays,
                      title: tr('booking.dateRoom.departureDateLabel'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _dateSection(),
                          if (_season != null)
                            _ramadanNotice(LocaleState.locale.value.languageCode == 'ar'
                                ? 'السعر المعروض هو سعر هذا اليوم في موسم رمضان.'
                                : 'The price shown is this day’s Ramadan season price.')
                          else if (_showRamadanNotice)
                            _ramadanNotice(),
                        ],
                      ),
                    ),
                    if (_needsReturn) ...[
                      const SizedBox(height: 14),
                      _sectionCard(
                        icon: FontAwesomeIcons.rotateLeft,
                        title: LocaleState.locale.value.languageCode == 'ar'
                            ? 'موعد العودة من مكة'
                            : 'Bus back from Makkah',
                        child: _returnSection(),
                      ),
                    ],
                    // 2026-12-04 redesign: notes collapsed behind a link.
                    if (_showNotes) ...[
                      const SizedBox(height: 14),
                      _sectionCard(
                        icon: FontAwesomeIcons.noteSticky,
                        title: tr('booking.contact.notesLabel'),
                        child: _textField(
                            _notesCtrl, tr('booking.contact.notesHint'),
                            maxLines: 3),
                      ),
                    ] else
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton(
                          onPressed: () => setState(() => _showNotes = true),
                          child: Text(
                              '+ ${LocaleState.locale.value.languageCode == 'ar' ? 'أضف ملاحظة (اختياري)' : 'Add a note (optional)'}',
                              style: const TextStyle(
                                  color: AppColors.brand,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700)),
                        ),
                      ),
                    // 2026-12-04: pay method card also holds «احجز عبر واتساب»
                    // (under «ادفع عند الباص»), no longer beside the confirm button.
                    if (_payAtBusAvailable || _waBooking || _chatBooking) ...[
                      const SizedBox(height: 14),
                      _sectionCard(
                        icon: FontAwesomeIcons.wallet,
                        title: _onlinePayment
                            ? tr('booking.payMethod.title')
                            : (LocaleState.locale.value.languageCode == 'ar' ? 'أو احجز مع المكتب مباشرة' : 'Or book with the office directly'),
                        child: _payMethodSection(),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                            color: const Color(0xFFFFE4E4),
                            borderRadius: BorderRadius.circular(10)),
                        child: Text(_error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                color: Color(0xFFE84040), fontSize: 12.5)),
                      ),
                    ],
                    const SizedBox(height: 14),
                    _priceSummaryCard(),
                    // 2026-11-12: trip photos + videos as squares at the very bottom.
                    // bus seat: no trip photos (they show the hotel and rooms)
                    if (widget.trip.oneWayLeg == null && (_images.isNotEmpty || _videos.isNotEmpty)) ...[
                      const SizedBox(height: 14),
                      _sectionCard(
                        icon: FontAwesomeIcons.images,
                        title: LocaleState.locale.value.languageCode == 'ar'
                            ? 'صور وفيديو الرحلة'
                            : 'Trip photos & videos',
                        child: TripMediaGrid(images: _images, videos: _videos),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          _confirmBar(),
        ]),
      ),
    );
  }

  Widget _confirmBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.border))),
      child: SafeArea(
        top: false,
        // 2026-12-04 redesign: total (same live calc as the summary card —
        // persons, private room, extra rooms) on the start side, then the button.
        child: Row(children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  LocaleState.locale.value.languageCode == 'ar'
                      ? 'الإجمالي · $_personsCount فرد'
                      : 'Total · $_personsCount',
                  style: const TextStyle(
                      fontSize: 11.5, color: AppColors.muted)),
              const SizedBox(height: 2),
              if (_privateRoomApplies && _quoteLoading)
                const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: AppColors.blue))
              else
                Text(_totalText(),
                    style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: AppColors.text)),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: ElevatedButton(
              onPressed: _submitting ? null : () => _submit(),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.blue,
                minimumSize: const Size.fromHeight(54),
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: _submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : Text(_ctaLabel(),
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w800)),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _sectionCard(
      {required FaIconData icon,
      required String title,
      required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          FaIcon(icon, size: 15, color: AppColors.blue),
          const SizedBox(width: 8),
          Expanded(
            child: Text(title,
                style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.text)),
          ),
        ]),
        const SizedBox(height: 12),
        child,
      ]),
    );
  }

  /// Name + WhatsApp number (both required) — same as the website's
  /// booking form. Travelers' names/documents come later, on tracking.
  Widget _personalInfoRows(AppState app) {
    final isAr = LocaleState.locale.value.languageCode == 'ar';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _fieldLabel('${isAr ? 'الاسم' : 'Full name'} *'),
      const SizedBox(height: 6),
      _textField(_nameCtrl, isAr ? 'اكتب اسمك' : 'Your name'),
      const SizedBox(height: 10),
      _fieldLabel('${isAr ? 'رقم الواتساب' : 'WhatsApp number'} *'),
      const SizedBox(height: 6),
      _textField(_waCtrl, _egp ? '01X XXXX XXXX' : '+966 5X XXX XXXX',
          keyboardType: TextInputType.phone,
          formatters: [WesternDigitsFormatter()],
          ltr: true),
      const SizedBox(height: 8),
      Text(
          !_onlinePayment
              ? (isAr
                  ? 'لا يوجد دفع الآن: أرسل طلبك وسيتواصل معك المكتب من محادثة التطبيق أو على رقمك لتأكيده.'
                  : 'No payment now: send your request and the office will contact you in the app chat or on your number.')
              : isAr
              ? 'بيانات المعتمرين (الأسماء والهويات) تُدخلها بعد الدفع من شاشة تتبع الرحلة.'
              : "Travelers' names and IDs are entered after payment, on the trip tracking screen.",
          style: const TextStyle(
              fontSize: 11.5,
              color: AppColors.brand,
              fontWeight: FontWeight.w600,
              height: 1.5)),
    ]);
  }

  /// 2026-12-01: Saudi trips whose chosen date falls between 25 Sha'ban
  /// and the end of Ramadan show a price-rise notice (10–70 SAR/person).
  bool get _showRamadanNotice {
    final iso = _selectedDate?.departureDate ??
        (_dates.length == 1 ? _dates.first.departureDate : null);
    final d = iso == null ? null : DateTime.tryParse(iso);
    if (d == null || !RamadanSeason.contains(d)) return false;
    final cur = widget.trip.price.toUpperCase();
    // «ريال» alone = Saudi riyal (shortCurrency); other riyals keep a country word.
    return cur.contains('SAR') || cur.contains('سعود') || cur.contains('SAUDI') ||
        cur.trim().endsWith('ريال');
  }

  Widget _ramadanNotice([String? text]) => Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF7E6),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFF0C674)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: FaIcon(FontAwesomeIcons.moon,
                size: 15, color: Color(0xFFB45309)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text ?? tr('booking.dateRoom.ramadanNotice'),
                style: const TextStyle(
                    fontSize: 13,
                    height: 1.6,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF7C4A03))),
          ),
        ]),
      );

  Widget _dateSection() {
    if (_datesLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(child: CircularProgressIndicator(color: AppColors.blue)),
      );
    }
    if (_dates.isEmpty) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr('booking.dateRoom.loadError'),
            style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: _loadDates,
          icon: const Icon(Icons.refresh, size: 16, color: AppColors.brand),
          label: Text(tr('booking.payment.retryButton'),
              style: const TextStyle(
                  color: AppColors.brand, fontWeight: FontWeight.w700)),
        ),
      ]);
    }
    if (!_needsDateChoice) {
      // A single possible date — same as the website's `isSingleFixedDate`
      // hidden-input case: shown, not chosen.
      return _dateOption(_dates.first, interactive: false);
    }
    // 'daily'/'recurring' trips can have dozens/hundreds of valid candidate
    // dates (see `ApiTrip.datesAreComputed`) — same as the website, that's
    // a calendar picker constrained to the valid set, not a flat
    // scrollable list of every option.
    if (_datesAreComputed) return _computedDatePicker();
    return Column(children: [for (final d in _dates) _dateOption(d)]);
  }

  Widget _returnSection() {
    final isAr = LocaleState.locale.value.languageCode == 'ar';
    final slots = _returnSlots;
    if (_selectedDate == null || slots.isEmpty) {
      return Text(
          _selectedDate == null
              ? (isAr ? 'اختر تاريخ الذهاب أولًا.' : 'Choose your departure date first.')
              : (isAr
                  ? 'لا يوجد باص عودة خلال 30 يومًا من هذا التاريخ، اختر تاريخًا آخر.'
                  : 'No bus back within 30 days of this date, choose another one.'),
          style: const TextStyle(fontSize: 12.5, color: AppColors.muted));
    }
    return DropdownButtonFormField<String>(
      key: ValueKey('return-${_selectedDate!.departureDate}'),
      initialValue: _chosenReturn,
      isExpanded: true,
      hint: Text(isAr ? 'اختر موعد العودة' : 'Choose a bus',
          style: const TextStyle(fontSize: 13, color: AppColors.muted)),
      decoration: InputDecoration(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: AppColors.border, width: 1.5)),
      ),
      items: [
        for (final s in slots)
          DropdownMenuItem(
              value: s,
              child: Text(_slotText(s),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.text))),
      ],
      onChanged: (v) => setState(() => _returnSlot = v),
    );
  }

  Widget _computedDatePicker() {
    final validDates = _dates
        .map((d) => DateTime.tryParse(d.departureDate))
        .whereType<DateTime>()
        .toSet();
    final selected = _selectedDate != null
        ? DateTime.tryParse(_selectedDate!.departureDate)
        : null;
    final label = selected != null
        ? '${selected.day} ${_monthShort[selected.month]} ${selected.year}'
        : tr('booking.dateRoom.chooseDate');
    return GestureDetector(
      onTap: () async {
        final now = DateTime.now();
        final picked = await showInstantDatePicker(
          context: context,
          title: tr('booking.dateRoom.chooseDate'),
          initialDate: selected ?? now,
          firstDate: now.subtract(const Duration(days: 1)),
          lastDate: validDates.isEmpty
              ? now
              : validDates.reduce((a, b) => a.isAfter(b) ? a : b),
          selectableDayPredicate: (day) => validDates.any((d) =>
              d.year == day.year && d.month == day.month && d.day == day.day),
        );
        if (picked == null) return;
        final iso =
            '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
        _pickDate(ApiTripDate(id: iso, departureDate: iso));
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
            border: Border.all(
                color: selected != null ? AppColors.blue : AppColors.border,
                width: selected != null ? 2 : 1.5),
            borderRadius: BorderRadius.circular(10),
            color: selected != null ? AppColors.blueLight : Colors.white),
        child: Row(children: [
          const FaIcon(FontAwesomeIcons.calendarDays,
              size: 16, color: AppColors.blue),
          const SizedBox(width: 10),
          Text(label,
              style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text)),
        ]),
      ),
    );
  }

  Widget _dateOption(ApiTripDate d, {bool interactive = true}) {
    final date = DateTime.tryParse(d.departureDate);
    final label = date != null
        ? '${date.day} ${_monthShort[date.month]} ${date.year}'
        : d.departureDate;
    final selected = interactive ? _selectedDate?.id == d.id : true;
    return GestureDetector(
      onTap: interactive
          ? () => _pickDate(selected ? null : d)
          : null,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
            border: Border.all(
                color: selected ? AppColors.blue : AppColors.border,
                width: selected ? 2 : 1.5),
            borderRadius: BorderRadius.circular(10),
            color: selected ? AppColors.blueLight : Colors.white),
        child: Row(children: [
          FaIcon(
              selected
                  ? FontAwesomeIcons.solidCircleCheck
                  : FontAwesomeIcons.circle,
              size: 16,
              color: selected ? AppColors.blue : AppColors.border),
          const SizedBox(width: 10),
          Text(label,
              style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text)),
        ]),
      ),
    );
  }

  /// Private-room toggle — shown only for 2+ persons, same as the website.
  Widget _privateRoomRow() {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: InkWell(
        onTap: () {
          setState(() => _privateRoom = !_privateRoom);
          _refreshPrivateRoomQuote();
        },
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
              color: _privateRoom ? AppColors.blueLight : Colors.white,
              border: Border.all(
                  color: _privateRoom ? AppColors.blue : AppColors.border,
                  width: 1.5),
              borderRadius: BorderRadius.circular(10)),
          child: Row(children: [
            Checkbox(
              value: _privateRoom,
              activeColor: AppColors.blue,
              onChanged: (v) {
                setState(() => _privateRoom = v ?? false);
                _refreshPrivateRoomQuote();
              },
            ),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('booking.travelers.privateRoomLabel'),
                        style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.text)),
                    Text(
                        _personsCount == 1 && _singleRoomPrice != null
                            ? '${tr('booking.travelers.privateRoomSingleHint')} ${NumberFormat('#,##0', 'en').format(_singleRoomPrice)}'
                            : tr('booking.travelers.privateRoomHint'),
                        style: const TextStyle(
                            fontSize: 10.5, color: AppColors.muted)),
                  ]),
            ),
          ]),
        ),
      ),
    );
  }

  /// The summary card's total as text ("" while the private quote loads).
  String _totalText() {
    final unitPrice =
        double.tryParse(_priceText.replaceAll(RegExp(r'[^0-9.]'), '')) ??
            0;
    final currency =
        _priceText.replaceAll(RegExp(r'[0-9.,]'), '').trim();
    if (_privateRoomApplies && _privateRoomTotal == null) return '';
    final total =
        (_privateRoomApplies ? _privateRoomTotal! : unitPrice * _personsCount) +
            _extraRoomsCost;
    if (total <= 0) return '';
    return '${NumberFormat('#,##0', 'en').format(total)} $currency';
  }

  /// "ادفع الآن / ادفع عند الباص" — same two options as the website.
  Widget _payMethodSection() {
    Widget option(bool onBus, FaIconData icon, String title, String hint) {
      final selected = _payAtBus == onBus;
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: InkWell(
          onTap: () => setState(() {
            _payAtBus = onBus;
            _payMethodTouched = true;
          }),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
                color: selected ? AppColors.blueLight : Colors.white,
                border: Border.all(
                    color: selected ? AppColors.blue : AppColors.border,
                    width: selected ? 2 : 1.5),
                borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  size: 20,
                  color: selected ? AppColors.blue : AppColors.muted),
              const SizedBox(width: 8),
              FaIcon(icon, size: 15, color: AppColors.blue),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.text)),
                      Text(hint,
                          style: const TextStyle(
                              fontSize: 10.5, color: AppColors.muted)),
                    ]),
              ),
            ]),
          ),
        ),
      );
    }

    final isAr = LocaleState.locale.value.languageCode == 'ar';
    final nowOption = option(false, FontAwesomeIcons.creditCard,
        tr('booking.payMethod.now'), tr('booking.payMethod.nowHint'));
    final onBusOption = option(
        true,
        FontAwesomeIcons.bus,
        tr('booking.payMethod.onBus'),
        _busDeposit > 0
            ? tr('booking.payMethod.onBusDepositHint').replaceAll(
                ':p', NumberFormat('#.##', 'en').format(_busDeposit))
            : tr('booking.payMethod.onBusHint'));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_payAtBusAvailable) ...[
        if (_depositFirst) ...[onBusOption, nowOption] else ...[nowOption, onBusOption],
      ] else if (_onlinePayment)
        nowOption,
      // «احجز عبر واتساب» — saves the booking (no online payment) and opens
      // WhatsApp with its details. Sits under «ادفع عند الباص».
      if (_waBooking || _chatBooking) ...[
        if (_onlinePayment) Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            const Expanded(child: Divider(color: AppColors.border)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(isAr ? 'أو' : 'or',
                  style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            ),
            const Expanded(child: Divider(color: AppColors.border)),
          ]),
        ),
        OutlinedButton.icon(
          onPressed: _submitting ? null : () => _chatBooking ? _submit(viaChat: true) : _submit(viaWhatsapp: true),
          icon: FaIcon(_chatBooking ? FontAwesomeIcons.comments : FontAwesomeIcons.whatsapp,
              size: 20, color: const Color(0xFF136B3A)),
          label: Text(_chatBooking ? (isAr ? 'احجز عبر الشات' : 'Book by chat') : tr('booking.whatsapp.button'),
              style: const TextStyle(
                  color: Color(0xFF136B3A),
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800)),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(50),
            backgroundColor: const Color(0xFFF0FAF3),
            side: const BorderSide(color: Color(0xFF1B8A4C), width: 1.5),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12)),
          ),
        ),
        const SizedBox(height: 6),
        Text(
            _chatBooking
                ? (isAr ? 'تتكلم مع المكتب وخدمة العملاء هنا في التطبيق، وتدفع بعد تأكيد التوافر' : 'Talk to the office and customer service here in the app; you pay after they confirm')
                : isAr
                ? 'نرسل تفاصيل حجزك للشركة على واتساب وتكمل معهم مباشرة'
                : 'We send your booking details on WhatsApp and you complete it with them',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
      ],
    ]);
  }

  /// 2026-12-04 redesign: compact trip card at the top (photo, title,
  /// days, price per person).
  Widget _tripMiniCard() {
    final t = widget.trip;
    final img = t.oneWayLeg == null ? t.networkImage : null; // bus seat: the bus icon
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: 64,
            height: 64,
            child: img != null && img.isNotEmpty
                ? Image.network(img,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        Container(color: AppColors.blueLight))
                : Container(
                    color: AppColors.blueLight,
                    alignment: Alignment.center,
                    child: const FaIcon(FontAwesomeIcons.bus,
                        size: 22, color: AppColors.blue)),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(RoomBadge.title(t.title, bedLabel: _bed?.label),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.text)),
                const SizedBox(height: 4),
                Text(
                    '$_cardLead$_priceText ${LocaleState.locale.value.languageCode == 'ar' ? 'للفرد' : '/ person'}',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.muted)),
              ]),
        ),
      ]),
    );
  }

  /// Confirm button text follows the chosen method.
  String _ctaLabel() {
    final isAr = LocaleState.locale.value.languageCode == 'ar';
    if (_payAtBusAvailable && _payAtBus) {
      return isAr ? 'احجز مقعدك' : 'Book your seat';
    }
    if (!_onlinePayment) return isAr ? 'إرسال طلب الحجز' : 'Send booking request';
    return isAr ? 'احجز وادفع الآن' : 'Book & pay now';
  }

  /// Shared room (default): per-person price × persons — computed locally,
  /// same rule as the server. Private room: the server's quoted family price.
  Widget _priceSummaryCard() {
    final unitPrice =
        double.tryParse(_priceText.replaceAll(RegExp(r'[^0-9.]'), '')) ??
            0;
    // Keep the spaces inside the currency name ("ريال سعودي", "Saudi Riyal (SAR)").
    final currency =
        _priceText.replaceAll(RegExp(r'[0-9.,]'), '').trim();
    final usePrivate = _privateRoomApplies && _privateRoomTotal != null;
    final total =
        (usePrivate ? _privateRoomTotal! : unitPrice * _personsCount) +
            _extraRoomsCost;
    var label = usePrivate
        ? '${tr('booking.summary.privateRoomPrice')} ($_personsCount${_roomsOffered && _roomsShown > 1 ? ' · ${_roomsText ?? _roomsShown}' : ''})'
        : '${tr('booking.summary.price')} (×$_personsCount)';
    if (_extraRoomsCost > 0) {
      label += ' + ${tr('booking.summary.extraRooms')} ×$_extraRooms';
    }
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: AppColors.blueLight, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        Expanded(
          child: Text(label,
              style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text)),
        ),
        if (_privateRoomApplies && _quoteLoading)
          const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: AppColors.blue))
        else
          Text('${NumberFormat('#,##0', 'en').format(total)} $currency',
              style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  color: AppColors.blue)),
      ]),
    );
  }

  Widget _fieldLabel(String text) => Text(text,
      style: const TextStyle(
          fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.muted));

  Widget _textField(TextEditingController ctrl, String hint,
      {TextInputType? keyboardType,
      int maxLines = 1,
      List<TextInputFormatter>? formatters,
      bool ltr = false}) {
    return TextField(
      controller: ctrl,
      keyboardType: keyboardType,
      inputFormatters: formatters,
      maxLines: maxLines,
      textAlign: TextAlign.right,
      textDirection: ltr ? TextDirection.ltr : null,
      style: const TextStyle(fontSize: 12.5, color: AppColors.text),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: AppColors.muted, fontSize: 12.5),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(9),
            borderSide: const BorderSide(color: AppColors.border, width: 1.5)),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(9),
            borderSide: const BorderSide(color: AppColors.border, width: 1.5)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(9),
            borderSide: const BorderSide(color: AppColors.blue, width: 1.5)),
      ),
    );
  }

  Widget _counterRow(
      String title, String hint, int value, ValueChanged<int> onChanged,
      {int min = 0}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.text)),
              if (hint.isNotEmpty)
                Text(hint,
                    style: const TextStyle(
                        fontSize: 10.5, color: AppColors.muted)),
            ]),
          ),
          // 2026-12-04: same as the site — framed box 162×66, padding 8, buttons 40×40.
          Container(
            width: 162,
            height: 66,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0), width: 1.5)),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _stepperBtn('−', () => onChanged(value > min ? value - 1 : value)),
                Expanded(
                    child: Text('$value',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            color: AppColors.text))),
                _stepperBtn('+', () => onChanged(value + 1)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepperBtn(String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
            color: const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(8)),
        alignment: Alignment.center,
        child: Text(label,
            style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.blue)),
      ),
    );
  }
}
