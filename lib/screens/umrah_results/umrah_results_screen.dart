import '../../services/location_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../utils/currency_label.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart' as intl;
import 'package:provider/provider.dart';
import '../../core/theme/app_colors.dart';
import '../../l10n/translations.dart';
import '../../models/api_trip.dart';
import '../../models/schedule_result.dart';
import '../../models/trip.dart';
import '../../models/umrah_result.dart';
import '../../state/app_state.dart';
import '../../state/country_state.dart';
import '../../state/locale_state.dart';
import '../../state/nav_state.dart';
import '../../widgets/assistant_entry.dart';
import '../../widgets/app_dropdown.dart';
import '../../widgets/app_header.dart';
import '../../widgets/h_scroll_auto.dart';
import '../../widgets/room_badge.dart';
import '../trip_detail/trip_detail_screen.dart';
import '../booking/booking_sheet.dart';

enum _SortMode {
  nearest,
  priceLowToHigh,
  priceHighToLow,
  ratingHighToLow,
  ratingLowToHigh,
  starsHighToLow,
  starsLowToHigh
}

const _sortLabels = {
  _SortMode.nearest: 'trip.filter.sort_nearest',
  _SortMode.priceLowToHigh: 'trip.filter.sort_price_low_high',
  _SortMode.priceHighToLow: 'trip.filter.sort_price_high_low',
  _SortMode.ratingHighToLow: 'trip.filter.sort_rating_high_low',
  _SortMode.ratingLowToHigh: 'trip.filter.sort_rating_low_high',
  _SortMode.starsHighToLow: 'trip.filter.sort_stars_high_low',
  _SortMode.starsLowToHigh: 'trip.filter.sort_stars_low_high',
};

const _kAll = '__all__';

/// Short currency label for the date strip, from the selected country
/// (was a hard-coded Egyptian "ج" for every country).
const _currencyShortAr = {
  'SAR': 'ر.س',
  'EGP': 'ج.م',
  'AED': 'د.إ',
  'KWD': 'د.ك',
  'QAR': 'ر.ق',
  'BHD': 'د.ب',
  'OMR': 'ر.ع',
  'JOD': 'د.أ',
  'MAD': 'د.م',
  'DZD': 'د.ج',
  'TND': 'د.ت',
  'IQD': 'د.ع',
  'YER': 'ر.ي',
  'SDG': 'ج.س',
};
String _currencyShort() {
  final code = CountryState.selected.value?.currencyCode;
  if (code == null) return '';
  return LocaleState.locale.value.languageCode == 'ar'
      ? (_currencyShortAr[code] ?? code)
      : code;
}

/// Arabic currency names as the API sends them → ISO code.
const _currencyCodeByName = {
  'ريال سعودي': 'SAR',
  'جنيه مصري': 'EGP',
  'درهم إماراتي': 'AED',
  'دينار كويتي': 'KWD',
  'ريال قطري': 'QAR',
  'دينار بحريني': 'BHD',
  'ريال عماني': 'OMR',
  'دينار أردني': 'JOD',
  'درهم مغربي': 'MAD',
  'دينار جزائري': 'DZD',
  'دينار تونسي': 'TND',
  'دينار عراقي': 'IQD',
  'ريال يمني': 'YER',
  'جنيه سوداني': 'SDG',
  'دولار أمريكي': 'USD',
};

/// Currency label on a result card: Arabic UI shows the short Arabic form
/// ("ريال سعودي" → "ر.س", "جنيه مصري" → "ج.م"); other languages show the
/// ISO code ("SAR", "EGP").
String _cardCurrency(String raw) {
  final name = tr(raw).trim();
  if (name.isEmpty) return '';
  final inParens = RegExp(r'\(([A-Za-z]{3})\)').firstMatch(name)?.group(1);
  final code = inParens?.toUpperCase() ??
      (RegExp(r'^[A-Za-z]{3}$').hasMatch(name) ? name.toUpperCase() : null) ??
      _currencyCodeByName[name];
  if (LocaleState.locale.value.languageCode == 'ar') {
    return _currencyShortAr[code] ?? name.split(RegExp(r'\s+')).first;
  }
  return code ?? CountryState.selected.value?.currencyCode ?? name;
}

// Best-effort city → country lookup, shared in spirit with TripListScreen's.
const _cityCountry = {
  'city.makkah': 'country.saudi',
  'city.madinah': 'country.saudi',
};

/// Mirrors `#pg-umrah-results` — search results with a date strip and filters.
class UmrahResultsScreen extends StatefulWidget {
  /// A date already picked on the search bar (`Y-m-d`) — defaults to today,
  /// same as the website's `/umrah/schedule` with no `?date=`.
  final String? initialDate;

  /// A trip type already picked on the search bar (API value: `economy` /
  /// `premium` / `vip`) — preselects the type filter; null means all.
  final String? initialType;
  const UmrahResultsScreen({super.key, this.initialDate, this.initialType});

  @override
  State<UmrahResultsScreen> createState() => _UmrahResultsScreenState();
}

class _UmrahResultsScreenState extends State<UmrahResultsScreen> {
  // Holds the display label [_fromApiTrip] puts on `UmrahResult.type`.
  late String _type = _typeLabel(widget.initialType);

  static String _typeLabel(String? apiType) => switch (apiType) {
        'vip' => 'VIP',
        'premium' => 'مميزة',
        'economy' => 'اقتصادية',
        _ => _kAll,
      };
  _SortMode _sort = _SortMode.nearest;
  String _country = _kAll;
  String _city = _kAll;
  String _route = _kAll;
  String _program = _kAll;
  bool _searchOpen = false;
  String _searchQuery = '';
  final _searchCtrl = TextEditingController();

  late String _selectedDate = widget.initialDate ?? _todayIso();
  List<DateStripEntry> _dateStrip = [];

  /// Marks the selected day in the date strip so we can scroll it into view —
  /// the strip always starts at today, so a date picked weeks ahead sat far
  /// off-screen and looked like it hadn't been selected at all.
  final GlobalKey _selectedDateKey = GlobalKey();

  void _scrollToSelectedDate() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _selectedDateKey.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(ctx,
          alignment: 0.5, duration: const Duration(milliseconds: 300));
    });
  }

  List<UmrahResult> _apiResults = [];

  /// «المقترح» from the server (one trip per featured company, rotating).
  List<UmrahResult> _apiSuggested = [];

  /// Days filter: '' | '1' | '2-3' | '4-7' | '8+'.
  String _duration = '';
  bool _loading = false;
  String? _loadedForCode;

  static String _todayIso() {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    CountryState.selected.addListener(_onCountryChanged);
    CountryState.detecting.addListener(_onCountryChanged);
    CountryState.selectedCityId.addListener(_onCountryChanged);
    GpsLocation.point.addListener(_onGps);
    NavState.searchRequest.addListener(_onSearchRequest);
    _maybeLoad();
  }

  /// A date/type picked on the home search bar (this screen is a tab now,
  /// so it receives the search instead of being pushed with it).
  void _onSearchRequest() {
    final req = NavState.searchRequest.value;
    if (req == null) return;
    if (req.showAll) {
      if (_type == _kAll) return;
      setState(() => _type = _kAll);
      _maybeLoad(force: true);
      return;
    }
    setState(() {
      _selectedDate = req.date ?? _todayIso();
      _type = _typeLabel(req.type);
    });
    _maybeLoad(force: true);
  }

  void _onCountryChanged() => _maybeLoad(force: true);

  void _onDateStripTap(DateStripEntry entry) {
    if (entry.date == _selectedDate) return;
    setState(() => _selectedDate = entry.date);
    _maybeLoad(force: true);
  }

  /// Real per-day matching trips + a real per-day price date-strip for the
  /// selected country/city/date — the website's `/umrah/schedule` equivalent
  /// (previously this screen fetched every trip in the country once and
  /// showed a fake, unconnected date strip on top — the date strip did
  /// nothing and no trip ever carried its searched date into booking).
  Future<void> _maybeLoad({bool force = false}) async {
    if (CountryState.detecting.value) return;
    final code = CountryState.selected.value?.code ?? 'EG';
    final cityId = CountryState.selectedCityId.value;
    final key = '$code:${cityId ?? ''}';
    if (!force && key == _loadedForCode || _loading) return;

    setState(() => _loading = true);
    final result = await context.read<AppState>().fetchSchedule(
          countryCode: code,
          cityId: cityId,
          date: DateTime.tryParse(_selectedDate),
        );
    if (!mounted) return;

    setState(() {
      _loadedForCode = key;
      _loading = false;
      if (result != null) {
        _dateStrip = result.dateStrip;
        _apiResults = result.trips.map((t) => _fromApiTrip(t, code)).toList();
        _apiSuggested = result.suggested.map((t) => _fromApiTrip(t, code)).toList();
      }
    });
    _scrollToSelectedDate();
  }

  UmrahResult _fromApiTrip(ApiTrip t, String countryCode) {
    final stars =
        '★' * t.hotelStars.clamp(0, 5) + '☆' * (5 - t.hotelStars.clamp(0, 5));
    return UmrahResult(
      apiId: t.id,
      id: '${t.id}',
      name: t.title,
      emoji: '🕋',
      bg: const LinearGradient(colors: [Color(0xFF8E6A28), Color(0xFFB8892F)]),
      networkImage: t.thumbnail ??
          (t.images != null && t.images!.isNotEmpty ? t.images!.first : null),
      hotel: t.hotelName == null ? '' : firstHotel(t.hotelName!),
      stars: stars,
      rating: t.hotelStars,
      type: switch (t.type) {
        'vip' => 'VIP',
        'premium' => 'مميزة',
        _ => 'اقتصادية',
      },
      days: '${t.durationDays}',
      busType: t.busType,
      travelers: t.type,
      price: t.price.toInt(),
      currency: t.currency,
      provider: t.companyName,
      providerColor: AppColors.green,
      providerLetter: t.companyName.isNotEmpty ? t.companyName[0] : '؟',
      providerLogo: t.companyLogo,
      vip: t.type == 'vip',
      premium: t.type == 'premium',
      featured: t.companyFeatured,
      feats: [
        if (t.hasFlight) 'feat.flight',
        if (t.hasTransport) 'feat.transport',
        if (t.hasGuide) 'feat.guide',
        if (t.hasVisits) 'feat.sightseeing',
        if (t.hotelStars >= 5) 'feat.hotel5star',
      ],
      stops: t.routeStops,
      countryCode: countryCode,
      roomOptions: t.roomOptions,
      bedOptions: t.bedCards,
      beds: t.ownBeds,
      depTime: t.departureTimesOn(DateTime.tryParse(_selectedDate)).isNotEmpty
          ? t.departureTimesOn(DateTime.tryParse(_selectedDate)).first
          : null,
      retTime: t.returnTimes.isNotEmpty ? t.returnTimes.first : null,
      payAtBus: t.payAtBus,
      hasGuide: t.hasGuide,
      oneWayLeg: t.oneWayLeg,
    );
  }

  String _destCity(UmrahResult t) =>
      t.stops.isNotEmpty ? t.stops.last.city : 'city.makkah';
  String _destCountry(UmrahResult t) =>
      _cityCountry[_destCity(t)] ?? _destCity(t);
  int _starCount(UmrahResult t) =>
      t.stars.split('').where((c) => c == '★').length;
  bool _visitsMadinah(UmrahResult t) =>
      t.stops.any((s) => s.city == 'city.madinah');

  /// Results scoped to the home country currently selected in [CountryState]
  /// — a different axis from `_country`/`_city` below, which filter by
  /// *destination* (Makkah vs Madinah) within that already-scoped list.
  List<UmrahResult> get _baseResults => _apiResults;

  bool _durationOk(UmrahResult t) {
    if (_duration.isEmpty) return true;
    final d = int.tryParse(t.days) ?? 0;
    return switch (_duration) {
      '1' => d == 1,
      '2-3' => d >= 2 && d <= 3,
      '4-7' => d >= 4 && d <= 7,
      '8+' => d >= 8,
      _ => true,
    };
  }

  /// «المقترح» after the same filters (shown only on the default order).
  List<UmrahResult> get _suggested =>
      _sort == _SortMode.nearest ? _filter(_apiSuggested) : const [];

  /// Main list, then one card per private room of every shown trip (as on the home page).
  List<UmrahResult> get _listWithRooms {
    final main = _results;
    final bases = [..._suggested, ...main];
    return [
      ...main,
      for (final t in bases)
        for (final e in (t.roomOptions.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
          t.withRoom(e.key, e.value),
      for (final t in bases)
        for (final o in t.bedOptions)
          if (o.beds != t.beds) t.withBeds(o),
    ];
  }

  List<UmrahResult> _filter(List<UmrahResult> src) {
    final query = _searchQuery.trim().toLowerCase();
    return src.where((t) {
      if (!_durationOk(t)) return false;
      if (_type != _kAll && t.type != _type) return false;
      if (_country != _kAll && _destCountry(t) != _country) return false;
      if (_city != _kAll && _destCity(t) != _city) return false;
      if (_route == 'makkah_only' && _visitsMadinah(t)) return false;
      if (_route == 'makkah_madinah' && !_visitsMadinah(t)) return false;
      if (_program != _kAll && t.programType != _program) return false;
      if (query.isNotEmpty) {
        final haystack = '${tr(t.name)} ${tr(t.hotel)} ${tr(t.provider)}'.toLowerCase();
        if (!haystack.contains(query)) return false;
      }
      return true;
    }).toList();
  }

  List<UmrahResult> get _results {
    final query = _searchQuery.trim().toLowerCase();
    // Other sorts: «المقترح» trips go back into the one list.
    final src = _sort == _SortMode.nearest ? _baseResults : [..._apiSuggested, ..._baseResults];
    var list = src.where((t) {
      if (!_durationOk(t)) return false;
      if (_type != _kAll && t.type != _type) return false;
      if (_country != _kAll && _destCountry(t) != _country) return false;
      if (_city != _kAll && _destCity(t) != _city) return false;
      if (_route == 'makkah_only' && _visitsMadinah(t)) return false;
      if (_route == 'makkah_madinah' && !_visitsMadinah(t)) return false;
      if (_program != _kAll && t.programType != _program) return false;
      if (query.isNotEmpty) {
        final haystack =
            '${tr(t.name)} ${tr(t.hotel)} ${tr(t.provider)}'.toLowerCase();
        if (!haystack.contains(query)) return false;
      }
      return true;
    }).toList();

    switch (_sort) {
      case _SortMode.priceLowToHigh:
        list.sort((a, b) => a.price.compareTo(b.price));
      case _SortMode.priceHighToLow:
        list.sort((a, b) => b.price.compareTo(a.price));
      case _SortMode.ratingHighToLow:
        list.sort((a, b) => b.rating.compareTo(a.rating));
      case _SortMode.ratingLowToHigh:
        list.sort((a, b) => a.rating.compareTo(b.rating));
      case _SortMode.starsHighToLow:
        list.sort((a, b) => _starCount(b).compareTo(_starCount(a)));
      case _SortMode.starsLowToHigh:
        list.sort((a, b) => _starCount(a).compareTo(_starCount(b)));
      case _SortMode.nearest:
        // Keep the server's order as-is: the chosen departure city's trips
        // first, then the nearest cities (featured companies already lead
        // inside each city group there).
        return list;
    }
    // Featured companies always lead, whatever the chosen sort — a stable
    // partition so the sort order still holds inside each group.
    return [
      ...list.where((t) => t.featured),
      ...list.where((t) => !t.featured),
    ];
  }

  /// The phone's GPS point arrived — re-rank only when no city is chosen.
  void _onGps() {
    if (CountryState.selectedCityId.value == null) _maybeLoad(force: true);
  }

  @override
  void dispose() {
    CountryState.selected.removeListener(_onCountryChanged);
    CountryState.detecting.removeListener(_onCountryChanged);
    CountryState.selectedCityId.removeListener(_onCountryChanged);
    GpsLocation.point.removeListener(_onGps);
    NavState.searchRequest.removeListener(_onSearchRequest);
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selectedDate = DateTime.tryParse(_selectedDate) ?? DateTime.now();
    return Scaffold(
      backgroundColor: AppColors.bg,
      // Only the date strip stays pinned; the header, the count row and the
      // trips all scroll together.
      body: CustomScrollView(slivers: [
        SliverToBoxAdapter(
            child: Container(
          height: 54,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(bottom: BorderSide(color: AppColors.border))),
          child: Row(children: [
            Image.asset('assets/images/omraway_kaaba.png',
                width: 40, fit: BoxFit.contain),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('trip.results.header_title'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: AppColors.text)),
                  Text(
                      '${tr(_baseResults.isNotEmpty ? _baseResults.first.stops.first.city : 'city.cairo')}'
                      ' ← '
                      '${tr(_baseResults.isNotEmpty ? _baseResults.first.stops.last.city : 'city.makkah')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 10.5, color: AppColors.muted)),
                ],
              ),
            ),
            const CountryButton(),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () => setState(() {
                _searchOpen = !_searchOpen;
                if (!_searchOpen) {
                  _searchCtrl.clear();
                  _searchQuery = '';
                }
              }),
              child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                      color: _searchOpen ? AppColors.greenLight : AppColors.bg,
                      shape: BoxShape.circle),
                  alignment: Alignment.center,
                  child: FaIcon(FontAwesomeIcons.magnifyingGlass,
                      size: 13,
                      color: _searchOpen ? AppColors.green : AppColors.muted)),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: _openFilterSheet,
              child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                      color: AppColors.bg, shape: BoxShape.circle),
                  alignment: Alignment.center,
                  child: const FaIcon(FontAwesomeIcons.sliders,
                      size: 13, color: AppColors.muted)),
            ),
          ]),
        )),
        if (_searchOpen)
          SliverToBoxAdapter(
              child: Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: TextField(
              controller: _searchCtrl,
              autofocus: true,
              onChanged: (v) => setState(() => _searchQuery = v),
              decoration: InputDecoration(
                isDense: true,
                hintText: tr('trip.results.search_hint'),
                prefixIcon: const Padding(
                  padding: EdgeInsets.all(10),
                  child: FaIcon(FontAwesomeIcons.magnifyingGlass,
                      size: 13, color: AppColors.muted),
                ),
                filled: true,
                fillColor: AppColors.bg,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none),
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
              ),
            ),
          )),
        const SliverToBoxAdapter(
            child: AssistantEntry(margin: EdgeInsets.fromLTRB(14, 10, 14, 10))),
        SliverPersistentHeader(
          pinned: true,
          delegate: _PinnedDateStrip(Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
            child: _dateStrip.isEmpty
                ? const SizedBox(
                    height: 66,
                    child: Center(
                        child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))))
                : HScrollAuto(
                    itemCount: _dateStrip.length,
                    spacing: 6,
                    itemBuilder: (context, i) {
                      final entry = _dateStrip[i];
                      final d = DateTime.parse(entry.date);
                      final selected = entry.date == _selectedDate;
                      return GestureDetector(
                        key: selected ? _selectedDateKey : null,
                        onTap: () => _onDateStripTap(entry),
                        child: Container(
                          width: 72,
                          height: 66,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 6),
                          decoration: BoxDecoration(
                            color: selected ? AppColors.green : Colors.white,
                            border: Border.all(
                                color: selected
                                    ? AppColors.green
                                    : AppColors.border,
                                width: 1.5),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Column(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                    intl.DateFormat(
                                            'EEE',
                                            LocaleState
                                                .locale.value.languageCode)
                                        .format(d),
                                    style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: selected
                                            ? Colors.white70
                                            : AppColors.muted)),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                      intl.DateFormat(
                                              'd MMM',
                                              LocaleState
                                                  .locale.value.languageCode)
                                          .format(d),
                                      maxLines: 1,
                                      style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: selected
                                              ? Colors.white
                                              : AppColors.muted)),
                                ),
                                Text(
                                    entry.minPrice != null
                                        ? '${entry.minPrice!.toInt()} ${_currencyShort()}'
                                        : '—',
                                    style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: selected
                                            ? Colors.white70
                                            : AppColors.green)),
                              ]),
                        ),
                      );
                    },
                  ),
          )),
        ),
        SliverToBoxAdapter(
            child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Row(children: [
            Expanded(
              child: Text(
                  '${_results.length + _suggested.length} ${tr('trip.results.trips_available')}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.text)),
            ),
            const SizedBox(width: 8),
            Text(
                intl.DateFormat(
                        'EEE d MMMM', LocaleState.locale.value.languageCode)
                    .format(selectedDate),
                style: const TextStyle(fontSize: 11, color: AppColors.muted)),
          ]),
        )),
        SliverToBoxAdapter(child: _durationChips()),
        if (_loading)
          const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                  child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2))))
        else if (_results.isEmpty && _suggested.isEmpty)
          SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                  child: Text(tr('trip.list.no_results'),
                      style: const TextStyle(color: AppColors.muted))))
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            sliver: Builder(builder: (context) {
              final sugg = _suggested;
              final rest = _listWithRooms;
              final items = <Object>[
                ...sugg,
                if (sugg.isNotEmpty && rest.isNotEmpty) '',
                ...rest,
              ];
              return SliverList.builder(
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final item = items[i];
                  if (item is String && item.isEmpty) return const SizedBox(height: 10);
                  if (item is String) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(2, 10, 2, 8),
                      child: Text(item,
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: item.startsWith('⭐') ? const Color(0xFF8A6420) : AppColors.text)),
                    );
                  }
                  final r = item as UmrahResult;
                  final trip = r.toTrip(
                      date: intl.DateFormat('d MMMM yyyy',
                              LocaleState.locale.value.languageCode)
                          .format(selectedDate));
                  return _ResultCard(
                    result: r,
                    suggested: sugg.contains(r),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => TripDetailScreen(
                            trip: trip, initialDate: _selectedDate))),
                    // "احجز الآن" → booking form; a room card opens with its size + «غرفة خاصة» ticked.
                    onBook: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => BookingSheet(
                            trip: trip, initialDate: _selectedDate))),
                  );
                },
              );
            }),
          ),
      ]),
    );
  }

  /// Two icon dropdown buttons, one each side: «نوع الرحلة» and «مدة الرحلة» (2026-11-28, same as the site).
  Widget _durationChips() {
    final durOpts = <String, String>{
      '': tr('trip.results.dur_all'),
      '1': tr('trip.results.dur_1'),
      '2-3': tr('trip.results.dur_2_3'),
      '4-7': tr('trip.results.dur_4_7'),
      '8+': tr('trip.results.dur_8'),
    };
    final typeOpts = <String, String>{
      _kAll: tr('filter.all'),
      'اقتصادية': tr('trip.filter.chip_economy'),
      'VIP': 'VIP',
      'مميزة': tr('trip.filter.chip_golden'),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
      child: Row(children: [
        _filterPill<String>(
          icon: Icons.sell_outlined,
          label: _type == _kAll ? tr('trip.filter.type') : (typeOpts[_type] ?? _type),
          active: _type != _kAll,
          value: _type,
          options: typeOpts,
          onSelected: (v) => setState(() => _type = v),
        ),
        const Spacer(),
        _filterPill<String>(
          icon: Icons.schedule_rounded,
          label: _duration.isEmpty ? tr('trip.results.length') : (durOpts[_duration] ?? _duration),
          active: _duration.isNotEmpty,
          value: _duration,
          options: durOpts,
          onSelected: (v) => setState(() => _duration = v),
        ),
      ]),
    );
  }

  Widget _filterPill<T>({
    required IconData icon,
    required String label,
    required bool active,
    required T value,
    required Map<T, String> options,
    required ValueChanged<T> onSelected,
  }) {
    const gold = Color(0xFFB8892F);
    final fg = active ? Colors.white : const Color(0xFF3B2F16);
    return PopupMenuButton<T>(
      initialValue: value,
      onSelected: onSelected,
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      itemBuilder: (_) => [
        for (final e in options.entries)
          PopupMenuItem<T>(
            value: e.key,
            child: Text(e.value,
                style: TextStyle(
                    fontWeight: e.key == value ? FontWeight.w900 : FontWeight.w600,
                    color: e.key == value ? gold : AppColors.text)),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: active ? gold : Colors.white,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? gold : const Color(0xFFD6B56D), width: 1.5),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 17, color: fg),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: fg)),
          const SizedBox(width: 4),
          Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: fg),
        ]),
      ),
    );
  }

  void _openFilterSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StatefulBuilder(
        builder: (context, setSheetState) {
          final countries = [
            _kAll,
            ...{for (final t in _baseResults) _destCountry(t)}
          ];
          final citiesInCountry = _country == _kAll
              ? _baseResults
              : _baseResults.where((t) => _destCountry(t) == _country);
          final cities = [
            _kAll,
            ...{for (final t in citiesInCountry) _destCity(t)}
          ];
          if (!cities.contains(_city)) _city = _kAll;

          return Container(
            padding: EdgeInsets.fromLTRB(
                16, 14, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
            decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                      child: Container(
                          width: 40,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 14),
                          decoration: BoxDecoration(
                              color: AppColors.border,
                              borderRadius: BorderRadius.circular(2)))),
                  Text(tr('trip.results.filter_sheet_title'),
                      style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.text)),
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(
                      child: AppDropdown<String>(
                        label: tr('trip.filter.type'),
                        value: _type,
                        accent: AppColors.green,
                        options: {
                          _kAll: tr('filter.all'),
                          'VIP': 'VIP',
                          'مميزة': tr('trip.filter.chip_golden'),
                          'اقتصادية': tr('trip.filter.chip_economy'),
                        },
                        onChanged: (v) =>
                            setState(() => setSheetState(() => _type = v!)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: AppDropdown<_SortMode>(
                        label: tr('trip.filter.sort'),
                        value: _sort,
                        accent: AppColors.green,
                        options: {
                          for (final m in _SortMode.values)
                            m: tr(_sortLabels[m]!)
                        },
                        onChanged: (m) =>
                            setState(() => setSheetState(() => _sort = m!)),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      child: AppDropdown<String>(
                        label: tr('trip.filter.country'),
                        value: _country,
                        accent: AppColors.green,
                        options: {
                          for (final c in countries)
                            c: c == _kAll ? tr('filter.all') : tr(c)
                        },
                        onChanged: (c) => setState(() => setSheetState(() {
                              _country = c!;
                              _city = _kAll;
                            })),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: AppDropdown<String>(
                        label: tr('trip.filter.city'),
                        value: _city,
                        accent: AppColors.green,
                        options: {
                          for (final c in cities)
                            c: c == _kAll ? tr('filter.all') : tr(c)
                        },
                        onChanged: (c) =>
                            setState(() => setSheetState(() => _city = c!)),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      child: AppDropdown<String>(
                        label: tr('trip.filter.route'),
                        value: _route,
                        accent: AppColors.green,
                        options: {
                          _kAll: tr('filter.all'),
                          'makkah_only': tr('trip.filter.route_makkah_only'),
                          'makkah_madinah':
                              tr('trip.filter.route_makkah_madinah'),
                        },
                        onChanged: (v) =>
                            setState(() => setSheetState(() => _route = v!)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: AppDropdown<String>(
                        label: tr('trip.filter.program'),
                        value: _program,
                        accent: AppColors.green,
                        options: {
                          _kAll: tr('filter.all'),
                          'trip.program.umrah': tr('trip.filter.program_umrah'),
                          'trip.program.umrahHajj':
                              tr('trip.filter.program_umrah_hajj'),
                          'trip.program.hajj': tr('trip.filter.program_hajj'),
                        },
                        onChanged: (v) =>
                            setState(() => setSheetState(() => _program = v!)),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.green,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10))),
                      child: Text(tr('trip.filter.apply'),
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800)),
                    ),
                  ),
                ]),
          );
        },
      ),
    );
  }
}

/// Keeps the date strip pinned under the status bar while the rest scrolls.
class _PinnedDateStrip extends SliverPersistentHeaderDelegate {
  final Widget child;
  _PinnedDateStrip(this.child);

  // 66px day cards + 10px vertical padding on each side.
  static const _height = 86.0;

  @override
  double get minExtent => _height;
  @override
  double get maxExtent => _height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      SizedBox.expand(child: child);

  @override
  bool shouldRebuild(_PinnedDateStrip old) => true;
}

/// 2026-12-04: airline-style ticket, same design as the website's search results
/// (/umrah/schedule): photo + title + gold days pill, company + tier, departure
/// time → bus → Makkah stop → Madinah, tags, perforation, return time, price + «احجز».
class _ResultCard extends StatelessWidget {
  final UmrahResult result;
  final VoidCallback onTap;
  final VoidCallback onBook;

  /// «★ مقترح» badge only on the trips picked for «المقترح».
  final bool suggested;
  const _ResultCard(
      {required this.result, required this.onTap, required this.onBook, this.suggested = false});

  static const _gold = LinearGradient(colors: [Color(0xFFB78B32), Color(0xFFE6C66F)]);
  static const _ink = Color(0xFF1A1408);
  static const _goldText = Color(0xFF8E6A28);
  static const _line = Color(0xFFE7D7B1);
  static const _muted = Color(0xFF6B7280);

  bool get _ar => LocaleState.locale.value.languageCode == 'ar';

  String _daysLabel(String d) {
    final n = int.tryParse(d) ?? 0;
    if (!_ar) return n == 1 ? '1 day' : '$n days';
    if (n == 1) return 'يوم';
    if (n == 2) return 'يومان';
    if (n >= 3 && n <= 10) return '$n أيام';
    return '$n يوماً';
  }

  /// «13:00» → «1:00 م» / «1:00 PM».
  String _time(String hm) {
    final p = hm.split(':');
    final h = int.tryParse(p.first) ?? 0;
    final m = p.length > 1 ? p[1].padLeft(2, '0').substring(0, 2) : '00';
    final h12 = h % 12 == 0 ? 12 : h % 12;
    final pm = h >= 12;
    return _ar ? '$h12:$m ${pm ? 'م' : 'ص'}' : '$h12:$m ${pm ? 'PM' : 'AM'}';
  }

  String _short(String city) =>
      tr(city).replaceAll('المكرمة', '').replaceAll('المنورة', '').trim();

  @override
  Widget build(BuildContext context) {
    final t = result;
    final stops = t.stops.length >= 2
        ? t.stops
        : const [TripStop('city.riyadh'), TripStop('city.makkah')];
    final from = tr(stops.first.city);
    final middle = stops.sublist(1, stops.length - 1);
    final to = tr(stops.last.city);
    final hasMadinah = stops.any((s) => s.city == 'city.madinah' || s.city.contains('المدينة'));
    final title = RoomBadge.title(tr(t.name), persons: t.roomPersons, bedLabel: t.bedLabel);
    final titleSize = title.length > 30 ? 13.5 : title.length > 17 ? 14.5 : 16.0;
    final oneWay = t.oneWayLeg == 'go'
        ? (_ar ? 'ذهاب فقط' : 'One way – to Makkah')
        : t.oneWayLeg == 'return'
            ? (_ar ? 'عودة فقط' : 'One way – return')
            : null;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: t.vip ? const Color(0xFFD9B45F) : const Color(0xFFEADBB8)),
          boxShadow: [
            if (t.vip) const BoxShadow(color: Color(0xFFFBF5E8), spreadRadius: 3),
            BoxShadow(
                color: const Color(0xFF785A1E).withValues(alpha: 0.08),
                blurRadius: 26,
                offset: const Offset(0, 10)),
          ],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 12, 13, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // ── photo + title + days pill / company + tier
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    width: 62,
                    height: 62,
                    child: t.networkImage != null
                        ? CachedNetworkImage(
                            imageUrl: t.networkImage!,
                            fit: BoxFit.cover,
                            fadeInDuration: const Duration(milliseconds: 150),
                            placeholder: (_, __) => Container(color: const Color(0xFFF7F3EA)),
                            errorWidget: (_, __, ___) => _thumbFallback())
                        : _thumbFallback(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: Text(title,
                            style: TextStyle(
                                fontSize: titleSize,
                                height: 1.4,
                                fontWeight: FontWeight.w800,
                                color: const Color(0xFF111827))),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        margin: const EdgeInsets.only(top: 2),
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                            gradient: _gold,
                            borderRadius: BorderRadius.circular(999),
                            boxShadow: [
                              BoxShadow(
                                  color: const Color(0xFFB8892F).withValues(alpha: 0.25),
                                  blurRadius: 8,
                                  offset: const Offset(0, 3)),
                            ]),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const FaIcon(FontAwesomeIcons.clock, size: 10, color: _ink),
                          const SizedBox(width: 4),
                          Text(_daysLabel(t.days),
                              style: const TextStyle(
                                  fontSize: 11.5, fontWeight: FontWeight.w700, color: _ink)),
                        ]),
                      ),
                    ]),
                    const SizedBox(height: 6),
                    Wrap(
                        spacing: 8,
                        runSpacing: 5,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(tr(t.provider),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 12.5, fontWeight: FontWeight.w600, color: _muted)),
                          _tierPill(t),
                        ]),
                  ]),
                ),
              ]),
              const SizedBox(height: 14),
              // ── timeline: departure → bus → [Makkah stop] → bus → destination
              Row(children: [
                _point(
                  big: t.depTime != null ? _time(t.depTime!) : from,
                  small: t.depTime != null ? from : (_ar ? 'الانطلاق' : 'Departure'),
                  bigIsCity: t.depTime == null,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Row(children: [
                    const Expanded(child: _RouteDash()),
                    _busDot(),
                    for (final s in middle) ...[
                      const Expanded(child: _RouteDash()),
                      Container(
                        height: 24,
                        padding: const EdgeInsets.symmetric(horizontal: 9),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                            gradient: _gold, borderRadius: BorderRadius.circular(999)),
                        child: Text(_short(s.city),
                            style: const TextStyle(
                                fontSize: 11.5, fontWeight: FontWeight.w700, color: _ink)),
                      ),
                      const Expanded(child: _RouteDash()),
                      _busDot(),
                    ],
                    const Expanded(child: _RouteDash()),
                  ]),
                ),
                const SizedBox(width: 8),
                _point(big: to, small: hasMadinah && middle.isNotEmpty ? (_ar ? 'المحطة الأخيرة' : 'Last stop') : (_ar ? 'الوصول' : 'Arrival'), bigIsCity: true),
              ]),
              const SizedBox(height: 12),
              // ── tags
              Wrap(spacing: 6, runSpacing: 6, children: [
                if (oneWay != null)
                  _tag(oneWay)
                else
                  _tag(hasMadinah ? (_ar ? 'مكة + المدينة' : 'Makkah + Madinah') : (_ar ? 'مكة فقط' : 'Makkah only')),
                if (t.rating > 0 && oneWay == null) _tag(_ar ? 'فندق ${t.rating} نجوم' : '${t.rating}★ hotel'),
                if (t.hotel.isNotEmpty && oneWay == null) _tag(tr(t.hotel)),
                if (t.busType != null) _tag(tr('trip.card.bus_seats').replaceAll(':n', t.busType!)),
                if (t.hasGuide && oneWay == null) _tag(_ar ? 'مرشد ديني' : 'Guide'),
                if (t.payAtBus)
                  _tag(_ar ? 'ادفع عند الباص' : 'Pay at the bus',
                      bg: const Color(0xFFECFDF5), fg: const Color(0xFF15803D)),
              ]),
            ]),
          ),
          // ── perforation with side notches
          SizedBox(
            height: 18,
            child: Stack(alignment: Alignment.center, children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 13),
                child: _Perforation(),
              ),
              PositionedDirectional(start: -9, child: _notch()),
              PositionedDirectional(end: -9, child: _notch()),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 8, 13, 12),
            // 2026-12-04: price at the start (right in Arabic), return time under it, «احجز» at the end.
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text.rich(
                        TextSpan(children: [
                          TextSpan(
                              text: intl.NumberFormat('#,##0', 'en').format(t.price),
                              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
                          TextSpan(
                              text: ' ${_cardCurrency(t.currency)}',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        ]),
                        maxLines: 1,
                        style: const TextStyle(color: Color(0xFF111827))),
                  ),
                  if (t.retTime != null)
                    Row(children: [
                      const FaIcon(FontAwesomeIcons.rotateLeft, size: 10, color: _goldText),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                            _ar ? 'العودة من مكة ${_time(t.retTime!)}' : 'Return from Makkah ${_time(t.retTime!)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: _muted)),
                      ),
                    ]),
                ]),
              ),
              const SizedBox(width: 10),
              GestureDetector(
                onTap: onBook,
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

  Widget _thumbFallback() => Container(
      color: const Color(0xFFF7F3EA),
      alignment: Alignment.center,
      child: const Text('🕋', style: TextStyle(fontSize: 26)));

  Widget _tierPill(UmrahResult t) {
    final (label, bg, fg, grad) = t.vip
        ? ('VIP', null, _ink, _gold)
        : t.premium
            ? (_ar ? 'مميزة' : 'Premium', const Color(0xFF3B2A18), const Color(0xFFE6C66F), null)
            : (_ar ? 'اقتصادية' : 'Economy', const Color(0xFFF7F3EA), const Color(0xFF3A2E1A), null);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
          color: bg, gradient: grad, borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (t.vip) ...[
          const FaIcon(FontAwesomeIcons.crown, size: 9, color: _ink),
          const SizedBox(width: 4),
        ],
        Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg)),
      ]),
    );
  }

  Widget _point({required String big, required String small, required bool bigIsCity}) =>
      ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 56, maxWidth: 96),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(big,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: bigIsCity ? 14.5 : 17,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF111827))),
          Text(small,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: _muted)),
        ]),
      );

  Widget _busDot() => Container(
        width: 26,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(
            color: const Color(0xFFFBF5E8),
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFFD9B45F))),
        child: const FaIcon(FontAwesomeIcons.bus, size: 11, color: _goldText),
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
          color: AppColors.bg,
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFFEADBB8))));
}

class _Perforation extends StatelessWidget {
  const _Perforation();

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final n = (c.maxWidth / 9).floor();
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var i = 0; i < n; i++)
              Container(width: 5, height: 1.5, color: _ResultCard._line),
          ],
        );
      });
}

class _RouteDash extends StatelessWidget {
  const _RouteDash();

  @override
  Widget build(BuildContext context) =>
      Container(height: 1.5, color: const Color(0xFFE7D7B1));
}
