import '../../services/location_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart' as intl;
import 'package:provider/provider.dart';
import '../../l10n/translations.dart';
import '../../models/api_trip.dart';
import '../../state/app_state.dart';
import '../../state/country_state.dart';
import '../../state/locale_state.dart';
import '../../state/nav_state.dart';
import '../../widgets/app_header.dart';
import '../auth/login_sheet.dart';
import '../booking/booking_sheet.dart';

/// «نقل فقط» tab (2026-12-04, replaced «لقطات» in the bottom bar): bus seats only, no hotel.
/// A date strip like the search page, then «ذهاب وعودة» / «ذهاب فقط» / «من مكة».
/// - ذهاب فقط = the offices' one-way price to Makkah (API `?leg=go`).
/// - من مكة   = one-way price back from Makkah (`?leg=return`), with a destination-city filter.
/// - ذهاب وعودة = the office's bus-only round-trip price (`?leg=round`, server default go + 15 / VIP + 25,
///   the office can change it), booked as one booking.
class TransportScreen extends StatefulWidget {
  const TransportScreen({super.key});

  @override
  State<TransportScreen> createState() => _TransportScreenState();
}

class _TransportScreenState extends State<TransportScreen> {
  String _mode = 'go'; // 'round' | 'go' | 'return'

  List<ApiTrip>? _go;
  List<ApiTrip>? _ret;
  List<ApiTrip>? _round;
  bool _loading = false;
  String? _loadedFor;
  late DateTime _date = _today();
  String? _toCity; // «من مكة» destination filter, null = all

  static const _gold = LinearGradient(colors: [Color(0xFFB78B32), Color(0xFFE6C66F)]);
  static const _ink = Color(0xFF1A1408);
  static const _muted = Color(0xFF6B7280);
  static const _border = Color(0xFFEADBB8);

  bool get _ar => LocaleState.locale.value.languageCode == 'ar';
  String get _lang => LocaleState.locale.value.languageCode;

  static DateTime _today() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  @override
  void initState() {
    super.initState();
    CountryState.selected.addListener(_reload);
    CountryState.selectedCityId.addListener(_reload);
    GpsLocation.point.addListener(_onGps);
    _load();
  }

  /// The phone's GPS point arrived — re-rank only when no city is chosen.
  void _onGps() {
    if (CountryState.selectedCityId.value == null) _load(force: true);
  }

  @override
  void dispose() {
    CountryState.selected.removeListener(_reload);
    CountryState.selectedCityId.removeListener(_reload);
    GpsLocation.point.removeListener(_onGps);
    super.dispose();
  }

  void _reload() => _load(force: true);

  String get _countryKey =>
      '${CountryState.selected.value?.code ?? 'SA'}:${CountryState.selectedCityId.value ?? ''}';

  Future<void> _load({bool force = false}) async {
    if (_loading || (!force && _loadedFor == _countryKey && _go != null)) return;
    setState(() => _loading = true);
    final state = context.read<AppState>();
    final code = CountryState.selected.value?.code ?? 'SA';
    final city = CountryState.selectedCityId.value;
    final res = await Future.wait([
      state.fetchTrips(countryCode: code, priorityCityId: city, leg: 'go', plainNames: true),
      state.fetchTrips(countryCode: code, priorityCityId: city, leg: 'return', plainNames: true),
      state.fetchTrips(countryCode: code, priorityCityId: city, leg: 'round', plainNames: true),
    ]);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _loadedFor = _countryKey;
      _go = res[0];
      _ret = res[1];
      // Only real round-trip rows (a server without the round leg would return every trip).
      _round = res[2].where((t) => t.oneWayLeg == 'round').toList();
      if (_toCity != null && !_destCities.contains(_toCity)) _toCity = null;
    });
  }

  /// Does the trip run on [d]? daily / weekly days (0 = Sunday … 6 = Saturday, like the server)
  /// / day of month / one date.
  bool _runsOn(ApiTrip t, DateTime d) {
    if (t.scheduleType == 'daily') return true;
    if (t.recurrenceDays.isNotEmpty) return t.recurrenceDays.contains(d.weekday % 7);
    if (t.recurrenceDayOfMonth != null) return t.recurrenceDayOfMonth == d.day;
    final next = t.nextDate == null ? null : DateTime.tryParse(t.nextDate!);
    if (next != null) return next.year == d.year && next.month == d.month && next.day == d.day;
    return t.scheduleType != 'one_time';
  }

  List<String> get _destCities {
    final seen = <String>[];
    for (final t in _ret ?? const <ApiTrip>[]) {
      final c = _short(t.oneWayTo ?? t.departureCityName ?? '');
      if (c.isNotEmpty && !seen.contains(c)) seen.add(c);
    }
    return seen;
  }

  /// Rows for the current mode and date: (trip, return trip for «ذهاب وعودة»).
  List<(ApiTrip, ApiTrip?)>? get _rows {
    if (_go == null || _ret == null) return null;
    switch (_mode) {
      case 'go':
        return [for (final t in _go!) if (_runsOn(t, _date)) (t, null)];
      case 'return':
        return [
          for (final t in _ret!)
            if (_runsOn(t, _date) &&
                (_toCity == null || _short(t.oneWayTo ?? t.departureCityName ?? '') == _toCity))
              (t, null)
        ];
      default:
        return [for (final t in _round ?? const <ApiTrip>[]) if (_runsOn(t, _date)) (t, t)];
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return Scaffold(
      backgroundColor: const Color(0xFFFAF8F3),
      appBar: AppHeader(
        onSearchTap: NavState.openSearch,
        onSignInTap: () => openLoginSheet(context),
      ),
      body: RefreshIndicator(
        color: const Color(0xFFB8892F),
        onRefresh: () => _load(force: true),
        child: ListView(
          padding: const EdgeInsets.only(bottom: 20),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('nav.transport'),
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.w900, color: Color(0xFF111827))),
                const SizedBox(height: 4),
                Text(
                    _ar
                        ? 'مقعد في الباص فقط بدون فندق — اختر اليوم ونوع الرحلة'
                        : 'A bus seat only, no hotel — pick the day and the trip type',
                    style: const TextStyle(fontSize: 12.5, color: _muted)),
              ]),
            ),
            const SizedBox(height: 12),
            _dateStrip(),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              child: _toggle(),
            ),
            if (_mode == 'return' && _destCities.length > 1) _cityChips(),
            const SizedBox(height: 14),
            if (rows == null)
              const Padding(
                padding: EdgeInsets.only(top: 60),
                child: Center(
                    child: SizedBox(
                        width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))),
              )
            else if (rows.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 50, 24, 0),
                child: Center(
                  child: Text(
                      _ar
                          ? 'لا توجد رحلات نقل في هذا اليوم — جرّب يوماً آخر'
                          : 'No transport trips on this day — try another day',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: _muted)),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Column(children: [for (final r in rows) _ticket(r.$1, ret: r.$2)]),
              ),
          ],
        ),
      ),
    );
  }

  // ── date strip (next 30 days), like the search page
  Widget _dateStrip() {
    final days = [for (var i = 0; i < 30; i++) _today().add(Duration(days: i))];
    return SizedBox(
      height: 64,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        itemCount: days.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final d = days[i];
          final on = d == _date;
          final dayName = i == 0
              ? (_ar ? 'اليوم' : 'Today')
              : i == 1
                  ? (_ar ? 'غداً' : 'Tomorrow')
                  : intl.DateFormat('EEEE', _lang).format(d);
          return GestureDetector(
            onTap: () => setState(() => _date = d),
            child: Container(
              width: 78,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: on ? _gold : null,
                color: on ? null : Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: on ? const Color(0xFFD9B45F) : _border),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(dayName,
                    maxLines: 1,
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: on ? _ink : _muted)),
                const SizedBox(height: 2),
                Text(intl.DateFormat('d MMM', _lang).format(d),
                    maxLines: 1,
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: on ? _ink : const Color(0xFF111827))),
              ]),
            ),
          );
        },
      ),
    );
  }

  Widget _toggle() {
    Widget seg(String mode, String label) {
      final on = _mode == mode;
      return Expanded(
        child: GestureDetector(
          onTap: () => setState(() => _mode = mode),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                gradient: on ? _gold : null, borderRadius: BorderRadius.circular(12)),
            child: Text(label,
                maxLines: 1,
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: on ? _ink : const Color(0xFF3A2E1A))),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: _border)),
      child: Row(children: [
        seg('round', _ar ? 'ذهاب وعودة' : 'Round trip'),
        const SizedBox(width: 4),
        seg('go', _ar ? 'ذهاب فقط' : 'To Makkah'),
        const SizedBox(width: 4),
        seg('return', _ar ? 'من مكة' : 'From Makkah'),
      ]),
    );
  }

  /// «من مكة»: where to — «الكل» + every destination city in the list.
  Widget _cityChips() {
    Widget chip(String? city) {
      final on = _toCity == city;
      return GestureDetector(
        onTap: () => setState(() => _toCity = city),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: on ? const Color(0xFF3B2A18) : Colors.white,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: on ? const Color(0xFF3B2A18) : _border),
          ),
          child: Text(city ?? (_ar ? 'كل المدن' : 'All cities'),
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: on ? const Color(0xFFE6C66F) : const Color(0xFF3A2E1A))),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: SizedBox(
        height: 36,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          children: [
            Center(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: Text(_ar ? 'إلى:' : 'To:',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _muted)),
              ),
            ),
            chip(null),
            for (final c in _destCities) ...[const SizedBox(width: 6), chip(c)],
          ],
        ),
      ),
    );
  }

  /// «13:00» → «1:00 م» / «1:00 PM».
  String _time(String hm) {
    final p = hm.split(':');
    final h = int.tryParse(p.first) ?? 0;
    final m = p.length > 1 ? p[1].padLeft(2, '0').substring(0, 2) : '00';
    final h12 = h % 12 == 0 ? 12 : h % 12;
    return _ar ? '$h12:$m ${h >= 12 ? 'م' : 'ص'}' : '$h12:$m ${h >= 12 ? 'PM' : 'AM'}';
  }

  String _short(String city) => city.replaceAll('المكرمة', '').replaceAll('المنورة', '').trim();

  String _money(num v) => intl.NumberFormat('#,##0', 'en').format(v);

  /// One ticket. [ret] is set on «ذهاب وعودة» (the same trip; its return times are shown).
  Widget _ticket(ApiTrip t, {ApiTrip? ret}) {
    final round = ret != null;
    final go = _mode != 'return';
    final city = _short((go ? t.oneWayFrom : t.oneWayTo) ?? t.departureCityName ?? '');
    final from = go ? city : 'مكة';
    final to = go ? 'مكة' : city;
    final times = go ? t.departureTimesOn(_date) : t.returnTimes;
    final backTimes = round ? ret.returnTimes : const <String>[];
    final daily = t.scheduleType == 'daily';
    final price = t.priceOn(_date); // the leg's price from the server (go / return / round) on the chosen day
    final cur = t.currency.split(' ').first;

    return GestureDetector(
      // 2026-12-28: a bus seat has no trip page (hotel, rooms) — the whole card opens the booking.
      onTap: () => _book(t),
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _border),
          boxShadow: [
            BoxShadow(
                color: const Color(0xFF785A1E).withValues(alpha: 0.08),
                blurRadius: 26,
                offset: const Offset(0, 10)),
          ],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 12, 13, 10),
            child: Column(children: [
              // company
              Row(children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 36,
                    height: 36,
                    child: t.companyLogo != null
                        ? CachedNetworkImage(
                            imageUrl: t.companyLogo!,
                            fit: BoxFit.cover,
                            errorWidget: (_, __, ___) => _logoFallback(t))
                        : _logoFallback(t),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t.companyName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w800, color: Color(0xFF111827))),
                    // same label as the website's cards
                    Text(_ar ? 'نقل فقط · بدون فندق' : 'Bus only · no hotel',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFFB45309))),
                  ]),
                ),
                if (t.busType != null)
                  _tag(tr('trip.card.bus_seats').replaceAll(':n', t.busType!)),
              ]),
              const SizedBox(height: 14),
              // from —bus— to
              Row(children: [
                _point(times.isNotEmpty ? _time(times.first) : from,
                    times.isNotEmpty ? from : (_ar ? 'الانطلاق' : 'Departure'),
                    isCity: times.isEmpty),
                const SizedBox(width: 8),
                Expanded(
                  child: Row(children: [
                    Expanded(child: Container(height: 1.5, color: const Color(0xFFE7D7B1))),
                    Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                          color: const Color(0xFFFBF5E8),
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0xFFD9B45F))),
                      child: FaIcon(round ? FontAwesomeIcons.rightLeft : FontAwesomeIcons.bus,
                          size: 12, color: const Color(0xFF8E6A28)),
                    ),
                    Expanded(child: Container(height: 1.5, color: const Color(0xFFE7D7B1))),
                  ]),
                ),
                const SizedBox(width: 8),
                _point(to, round ? (_ar ? 'والعودة' : 'and back') : (_ar ? 'الوصول' : 'Arrival'),
                    isCity: true),
              ]),
              const SizedBox(height: 12),
              Wrap(spacing: 6, runSpacing: 6, children: [
                _tag(round
                    ? (_ar ? 'ذهاب وعودة' : 'Round trip')
                    : go
                        ? (_ar ? 'ذهاب فقط' : 'One way')
                        : (_ar ? 'عودة فقط' : 'Return only')),
                if (round && backTimes.isNotEmpty)
                  _tag(_ar
                      ? 'العودة من مكة ${backTimes.map(_time).join(' أو ')}'
                      : 'Back from Makkah ${backTimes.map(_time).join(' or ')}'),
                if (daily) _tag(_ar ? 'يومياً' : 'Daily'),
                if (times.length > 1) _tag(times.skip(1).map(_time).join(' · ')),
                if (t.payAtBus)
                  _tag(_ar ? 'ادفع عند الباص' : 'Pay at the bus',
                      bg: const Color(0xFFECFDF5), fg: const Color(0xFF15803D)),
              ]),
            ]),
          ),
          SizedBox(
            height: 18,
            child: Stack(alignment: Alignment.center, children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 13),
                child: LayoutBuilder(
                    builder: (context, c) => Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            for (var i = 0; i < (c.maxWidth / 9).floor(); i++)
                              Container(width: 5, height: 1.5, color: const Color(0xFFE7D7B1)),
                          ],
                        )),
              ),
              PositionedDirectional(start: -9, child: _notch()),
              PositionedDirectional(end: -9, child: _notch()),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 8, 13, 12),
            // price at the start (right in Arabic), «احجز» at the end.
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text.rich(
                      TextSpan(children: [
                        TextSpan(
                            text: _money(price),
                            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
                        TextSpan(
                            text: ' $cur',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      ]),
                      style: const TextStyle(color: Color(0xFF111827))),
                  Text(
                      round
                          ? (_ar ? 'ذهاب وعودة للفرد' : 'Round trip per person')
                          : (_ar ? 'سعر المقعد للفرد' : 'Seat price per person'),
                      style: const TextStyle(fontSize: 11.5, color: _muted)),
                ]),
              ),
              const SizedBox(width: 10),
              GestureDetector(
                onTap: () => _book(t),
                child: Container(
                  height: 42,
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(gradient: _gold, borderRadius: BorderRadius.circular(12)),
                  child: Text(tr('trip.card.book'),
                      style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: _ink)),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  void _book(ApiTrip t) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => BookingSheet(
              trip: t.toTrip(day: _date), initialDate: intl.DateFormat('yyyy-MM-dd', 'en').format(_date))));

  Widget _logoFallback(ApiTrip t) => Container(
      color: const Color(0xFFFBF5E8),
      alignment: Alignment.center,
      child: Text(t.companyName.isNotEmpty ? t.companyName[0] : '؟',
          style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF8E6A28))));

  Widget _point(String big, String small, {required bool isCity}) => ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 60, maxWidth: 110),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(big,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: isCity ? 15 : 17, fontWeight: FontWeight.w800, color: const Color(0xFF111827))),
          Text(small,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: _muted)),
        ]),
      );

  Widget _tag(String s, {Color bg = const Color(0xFFF7F3EA), Color fg = const Color(0xFF3A2E1A)}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
        child: Text(s, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg)),
      );

  Widget _notch() => Container(
      width: 18,
      height: 18,
      decoration: BoxDecoration(
          color: const Color(0xFFFAF8F3),
          shape: BoxShape.circle,
          border: Border.all(color: _border)));
}
