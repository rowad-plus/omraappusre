import '../../services/location_service.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_colors.dart';
import '../../l10n/translations.dart';
import '../../widgets/app_header.dart';
import '../../widgets/assistant_entry.dart';
import '../../widgets/search_bar_widget.dart';
import '../../widgets/provider_scroller.dart';
import '../../widgets/trip_card_gold.dart';
import '../../widgets/design_umrah_banner.dart';
import '../../widgets/filter_chip_bar.dart';
import '../../models/provider_company.dart';
import '../auth/login_sheet.dart';
import '../trip_detail/trip_detail_screen.dart';
import '../booking/booking_sheet.dart';
import '../../state/nav_state.dart';
import '../trip_list/trip_list_screen.dart';
import '../company/company_profile_screen.dart';
import '../more/companies_directory_screen.dart';
import '../../models/trip.dart';
import '../../data/country_catalog.dart';
import '../../state/app_state.dart';
import '../../state/country_state.dart';

/// Mirrors `#pg-umrah` — now backed by the real Front trips API instead of
/// local seed data.
class UmrahScreen extends StatefulWidget {
  const UmrahScreen({super.key});

  @override
  State<UmrahScreen> createState() => _UmrahScreenState();
}

class _UmrahScreenState extends State<UmrahScreen> {
  int _filter = 0;
  static const _filterKeys = [
    'filter.all',
    'trip.filter.chip_economy',
    'trip.filter.chip_golden',
    'trip.filter.chip_vip',
    'trip.filter.route_makkah_only',
    'trip.filter.route_makkah_madinah',
    'trip.filter.program_hajj',
  ];

  String? _loadedForCode;
  bool _loading = false;
  List<Trip> _trips = [];
  List<ProviderCompany> _providers = [];

  @override
  void initState() {
    super.initState();
    CountryState.selected.addListener(_onCountryChanged);
    CountryState.detecting.addListener(_onCountryChanged);
    CountryState.selectedCityId.addListener(_onCountryChanged);
    GpsLocation.point.addListener(_onGps);
    _maybeLoad();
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
    super.dispose();
  }

  void _onCountryChanged() => _maybeLoad(force: true);

  Future<void> _maybeLoad({bool force = false}) async {
    if (CountryState.detecting.value) return;
    final code = CountryState.selected.value?.code ?? 'EG';
    final cityId = CountryState.selectedCityId.value;
    final key = '$code:${cityId ?? ''}';
    if (!force && key == _loadedForCode || _loading) return;

    setState(() => _loading = true);
    final state = context.read<AppState>();
    // Deliberately no `cityId:` filter here — a selected departure city is
    // a *priority*, not an exclusion (mirrors the website's own location-
    // picker behavior, see `HasTripHelpers::buildTripQuery()`'s `cityIds`
    // branch): the customer still sees every trip in their country, with
    // whichever one(s) depart from their chosen city surfaced first
    // instead of the rest of the country being hidden entirely.
    final apiTrips =
        await state.fetchTrips(countryCode: code, priorityCityId: cityId);
    if (!mounted) return;

    final companiesById = <int, ProviderCompany>{};
    // Featured companies first so they also lead the providers strip.
    final byRank = [
      ...apiTrips.where((t) => t.companyFeatured),
      ...apiTrips.where((t) => !t.companyFeatured),
    ];
    for (final t in byRank) {
      if (t.companyId != null && !companiesById.containsKey(t.companyId)) {
        companiesById[t.companyId!] = ProviderCompany(
          id: t.companyId,
          name: t.companyName,
          color: AppColors.green,
          letter: t.companyName.isNotEmpty ? t.companyName[0] : '؟',
          logo: t.companyLogo,
          stars: '★★★★★',
          trips: apiTrips.where((x) => x.companyId == t.companyId).length,
          handle: t.companyName,
          countryCode: code,
        );
      }
    }

    final trips = apiTrips.map((t) => t.toTrip()).toList();
    // The server already ranks the user's city first (chosen city, else the
    // phone's location), then the nearest cities, featured companies first
    // inside each city — keep that order; never put another city's
    // featured trips ahead of the user's own city.
    final prioritized = cityId == null
        ? trips
        : [
            ...trips.where((t) => t.departureCityId == cityId),
            ...trips.where((t) => t.departureCityId != cityId),
          ];

    setState(() {
      _loadedForCode = key;
      _loading = false;
      _trips = prioritized;
      _providers = companiesById.values.take(8).toList();
    });
  }

  bool _visitsMadinah(Trip t) => t.stops.any((s) => s.city == 'city.madinah');

  /// Chip keys for the current country — Saudi gets the two bus chips after VIP.
  List<String> get _chipKeys {
    if (CountryState.selected.value?.code != 'SA') return _filterKeys;
    return [
      ..._filterKeys.take(4),
      'trip.filter.bus_go',
      'trip.filter.bus_return',
      ..._filterKeys.skip(4),
    ];
  }

  void _onChip(int i) {
    final key = _chipKeys[i];
    if (key == 'trip.filter.bus_go' || key == 'trip.filter.bus_return') {
      _openBusLeg(key == 'trip.filter.bus_go' ? 'go' : 'return', tr(key));
      return;
    }
    _openFilterChip(_filterKeys.indexOf(key));
  }

  /// One-way buses from the API (`?leg=`), priced at the offices' one-way prices.
  Future<void> _openBusLeg(String leg, String title) async {
    final state = context.read<AppState>();
    final api = await state.fetchTrips(
        countryCode: 'SA', priorityCityId: CountryState.selectedCityId.value, leg: leg);
    if (!mounted) return;
    _openList(title, api.map((t) => t.toTrip()).toList());
  }

  void _openFilterChip(int index) {
    late final List<Trip> trips;
    switch (index) {
      case 1:
        trips = _trips.where((t) => t.type == 'trip.type.economy').toList();
      case 2:
        trips = _trips.where((t) => t.premium).toList();
      case 3:
        trips = _trips.where((t) => t.vip).toList();
      case 4:
        trips = _trips.where((t) => !_visitsMadinah(t)).toList();
      case 5:
        trips = _trips.where(_visitsMadinah).toList();
      case 6:
        trips =
            _trips.where((t) => t.programType == 'trip.program.hajj').toList();
      default:
        trips = _trips;
    }
    _openList(tr(_filterKeys[index]), trips);
  }

  void _openDetail(Trip trip) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => TripDetailScreen(trip: trip)));
  }

  void _openBooking(Trip trip) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => BookingSheet(trip: trip)));
  }

  /// Home gold cards: one per row on phones, two side by side on wide
  /// screens (tablets / iPad / an unfolded Galaxy Fold, 600px+).
  Widget _goldCardGrid(List<Trip> baseTrips) {
    final trips = expandRoomCards(baseTrips);
    return LayoutBuilder(builder: (context, c) {
      Widget card(Trip t) => TripCardGold(
          trip: t, onTap: () => _openDetail(t), onBook: () => _openBooking(t));
      if (c.maxWidth < 600) {
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final t in trips) card(t)]);
      }
      return Column(children: [
        for (var i = 0; i < trips.length; i += 2)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: card(trips[i])),
            const SizedBox(width: 12),
            Expanded(
                child: i + 1 < trips.length
                    ? card(trips[i + 1])
                    : const SizedBox.shrink()),
          ]),
      ]);
    });
  }

  void _openList(String title, List<Trip> trips) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) =>
          TripListScreen(title: title, trips: trips, accent: AppColors.green),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final vipTrips = _trips.where((t) => t.vip).toList();
    final premiumTrips = _trips.where((t) => t.premium).toList();
    final economyTrips = _trips.where((t) => !t.vip && !t.premium).toList();
    // Trips from the user's own city (or within 150 km) come first —
    // VIP, premium, economy among them — and only then other cities.
    final cityId = CountryState.selectedCityId.value;
    bool isLocal(Trip t) =>
        t.nearYou ?? (cityId != null && t.departureCityId == cityId);
    List<Trip> tiered(Iterable<Trip> list) => [
          ...list.where((t) => t.vip),
          ...list.where((t) => !t.vip && t.premium),
          ...list.where((t) => !t.vip && !t.premium),
        ];
    final allTrips = [
      ...tiered(_trips.where(isLocal)),
      ...tiered(_trips.where((t) => !isLocal(t))),
    ];

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppHeader(
        onSearchTap: NavState.openSearch,
        onSignInTap: () => openLoginSheet(context),
      ),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SearchBarWidget(
              destIcon: FontAwesomeIcons.kaaba,
              accent: AppColors.green,
              hint: tr('trip.umrah.search_hint'),
              onGo: (date, type) => NavState.openSearch(
                  type: type,
                  date: date == null
                      ? null
                      : '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}'),
            ),
            const AssistantEntry(banner: true),
            FilterChipBar(
                labels: _chipKeys.map(tr).toList(),
                selected: _filter,
                accent: AppColors.green,
                onSelect: (i) {
                  setState(() => _filter = i);
                  _onChip(i);
                }),
            ValueListenableBuilder<bool>(
              valueListenable: CountryState.detecting,
              builder: (context, detecting, _) {
                if (detecting || _loading) return _buildDetectingSkeleton();
                if (vipTrips.isEmpty &&
                    premiumTrips.isEmpty &&
                    economyTrips.isEmpty) {
                  return _buildNoContentState();
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Every package in one list, one under another (VIP,
                    // then premium, then economy; the corner ribbon marks
                    // the tier). The design-your-umrah strip sits after
                    // the 3rd card.
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(children: [
                              Expanded(
                                child: Text(
                                    '${tr('trip.umrah.all_section_title')} (${allTrips.length})',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 19,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.text)),
                              ),
                              const SizedBox(width: 8),
                              GestureDetector(
                                onTap: () => NavState.openSearch(),
                                child: Text(tr('common.viewAll'),
                                    style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.brandDark)),
                              ),
                            ]),
                            const SizedBox(height: 12),
                            // 2026-11-30: one list; the design-your-umrah
                            // banner moved to the end of the page.
                            _goldCardGrid(allTrips),
                          ]),
                    ),
                    if (_providers.isNotEmpty)
                      ProviderScroller(
                          title: tr('trip.umrah.providers_title'),
                          providers: _providers,
                          moreColor: AppColors.green,
                          onMoreTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                  builder: (_) =>
                                      const CompaniesDirectoryScreen())),
                          onProviderTap: (p) {
                            if (p.id == null) return;
                            Navigator.of(context).push(MaterialPageRoute(
                                builder: (_) => CompanyProfileScreen(
                                    companyId: p.id!, fallbackName: p.name)));
                          }),
                    // «صمّم عمرتك» banner at the very end of the home page.
                    const DesignUmrahBanner(),
                    const SizedBox(height: 12),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetectingSkeleton() {
    return const Padding(
      padding: EdgeInsets.all(24),
      child: Center(
          child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2))),
    );
  }

  Widget _buildNoContentState() {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          const FaIcon(FontAwesomeIcons.mapLocationDot,
              size: 32, color: AppColors.muted),
          const SizedBox(height: 12),
          Text(tr('trip.country.no_content_title'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.muted)),
          const SizedBox(height: 14),
          ElevatedButton(
            onPressed: () => CountryState.selected.value = CountryCatalog.egypt,
            style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.green,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10))),
            child: Text(tr('trip.country.no_content_cta'),
                style: const TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }
}
