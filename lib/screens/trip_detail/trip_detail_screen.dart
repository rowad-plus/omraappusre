import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/bus_times.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/trip_tier_style.dart';
import '../../l10n/translations.dart';
import '../../models/api_trip.dart';
import '../../models/trip.dart';
import '../../state/app_state.dart';
import '../../state/locale_state.dart';
import '../../widgets/bed_type_picker.dart';
import '../../widgets/room_badge.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/h_scroll_auto.dart';
import '../../widgets/trip_card_parts.dart';
import '../../widgets/trip_media_grid.dart';
import 'dart:ui' show ImageFilter;
import '../../models/api_hotel.dart';
import '../auth/login_sheet.dart';
import '../hotel/hotel_screen.dart';
import '../booking/booking_sheet.dart';

class _ProgStep {
  final String day;
  final String title;
  final String loc;
  final List<String> acts;
  const _ProgStep(this.day, this.title, this.loc, this.acts);
}

const _umrahProgram = [
  _ProgStep('١', 'trip.detail.itinerary.step1_title',
      'trip.detail.itinerary.step1_loc', [
    'trip.detail.itinerary.step1_act1',
    'trip.detail.itinerary.step1_act2',
    'trip.detail.itinerary.step1_act3'
  ]),
  _ProgStep('٢', 'trip.detail.itinerary.step2_title',
      'trip.detail.itinerary.step2_loc', [
    'trip.detail.itinerary.step2_act1',
    'trip.detail.itinerary.step2_act2',
    'trip.detail.itinerary.step2_act3'
  ]),
  _ProgStep('٣', 'trip.detail.itinerary.step3_title',
      'trip.detail.itinerary.step3_loc', [
    'trip.detail.itinerary.step3_act1',
    'trip.detail.itinerary.step3_act2',
    'trip.detail.itinerary.step3_act3'
  ]),
  _ProgStep('٤', 'trip.detail.itinerary.step4_title', 'city.madinah', [
    'trip.detail.itinerary.step4_act1',
    'trip.detail.itinerary.step4_act2',
    'trip.detail.itinerary.step4_act3'
  ]),
  _ProgStep('٥', 'trip.detail.itinerary.step5_title', 'city.madinah', [
    'trip.detail.itinerary.step5_act1',
    'trip.detail.itinerary.step5_act2',
    'trip.detail.itinerary.step5_act3'
  ]),
  _ProgStep(
      '🕊️',
      'trip.detail.itinerary.step6_title',
      'trip.detail.itinerary.step6_loc',
      ['trip.detail.itinerary.step6_act1', 'trip.detail.itinerary.step6_act2']),
];

class _DateOption {
  final String month;
  final String day;
  final String price;
  const _DateOption(this.month, this.day, this.price);
}

const _sampleDates = [
  _DateOption('trip.detail.month.march', '٠٥', '٢٥,٠٠٠ ج'),
  _DateOption('trip.detail.month.march', '١٢', '٢٧,٠٠٠ ج'),
  _DateOption('trip.detail.month.april', '٠٢', '٢٥,٠٠٠ ج'),
  _DateOption('trip.detail.month.april', '١٦', '٢٩,٠٠٠ ج'),
  _DateOption('trip.detail.month.may', '٠١', '٢٦,٠٠٠ ج'),
];

const _monthShort = [
  '', 'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
  'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر',
];

/// Mirrors `#pg-detail` populated by `openDetail(data)` in rehlaty.html.
/// When [trip] carries a real backend id, the full record (real itinerary,
/// dates, photos) is fetched and takes over from the placeholder content.
class TripDetailScreen extends StatefulWidget {
  final Trip trip;
  /// A date already picked on the search page (`Y-m-d`) — see
  /// `BookingSheet.initialDate`, threaded straight through to it.
  final String? initialDate;
  const TripDetailScreen({super.key, required this.trip, this.initialDate});

  @override
  State<TripDetailScreen> createState() => _TripDetailScreenState();
}

class _TripDetailScreenState extends State<TripDetailScreen> {
  bool _saved = false;
  bool _compared = false;
  int _selectedDate = 0;
  ApiTrip? _detail;

  /// Opened for a bus seat only: nothing about a hotel, a stay or its program may show.
  bool get _seat => widget.trip.oneWayLeg != null;
  bool get _ar => LocaleState.locale.value.languageCode == 'ar';
  bool _loadingDetail = false;

  @override
  void initState() {
    super.initState();
    if (widget.trip.apiId != null) {
      _loadingDetail = true;
      context.read<AppState>().fetchTripDetail(widget.trip.apiId!, leg: widget.trip.oneWayLeg, part: widget.trip.legPart).then((d) {
        if (!mounted) return;
        setState(() {
          _detail = d;
          _loadingDetail = false;
          _saved = d?.isFavorited ?? false;
          _compared = d?.isCompared ?? false;
        });
      });
    }
  }

  Future<void> _toggleSaved() async {
    if (!context.read<AppState>().isLoggedIn) {
      openLoginSheet(context, toSearch: false);
      return;
    }
    final tripId = widget.trip.apiId;
    if (tripId == null) {
      setState(() => _saved = !_saved);
      return;
    }
    final previous = _saved;
    setState(() => _saved = !_saved);
    final active = await context.read<AppState>().toggleFavorite(tripId);
    if (!mounted) return;
    if (active == null) setState(() => _saved = previous);
  }

  /// Mirrors the website's own 3-trip cap exactly (see
  /// `Api\ComparisonController::toggle()`) — surfaces that as a toast
  /// instead of silently failing.
  Future<void> _toggleCompared() async {
    if (!context.read<AppState>().isLoggedIn) {
      openLoginSheet(context, toSearch: false);
      return;
    }
    final tripId = widget.trip.apiId;
    if (tripId == null) return;
    final previous = _compared;
    setState(() => _compared = !_compared);
    final result = await context.read<AppState>().toggleComparison(tripId);
    if (!mounted) return;
    if (result == 'max_reached') {
      setState(() => _compared = previous);
      showAppToast(context, '⚠️ ${tr('comparisons.max_reached')}');
    } else if (result is bool) {
      showAppToast(context,
          result ? tr('comparisons.added_toast') : tr('comparisons.removed_toast'));
    } else {
      setState(() => _compared = previous);
    }
  }

  void _openBooking() {
    if (!context.read<AppState>().isLoggedIn) {
      openLoginSheet(context, toSearch: false);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => BookingSheet(trip: widget.trip, initialDate: widget.initialDate),
    ));
  }

  /// True once detail has loaded and the trip genuinely has no server-side
  /// day-by-day program — [_program] is about to fall back to the generic
  /// placeholder itinerary, which needs to say so instead of looking real.
  bool get _usingSampleProgram =>
      !_loadingDetail && (_detail?.programs == null || _detail!.programs!.isEmpty);

  /// Same idea for [_dates] falling back to made-up sample dates/prices.
  bool get _usingSampleDates =>
      !_loadingDetail && (_detail?.dates == null || _detail!.dates!.isEmpty);

  List<_ProgStep> get _program {
    final programs = _detail?.programs;
    if (programs == null || programs.isEmpty) return _umrahProgram;
    return programs
        .map((p) => _ProgStep(
              '${p.dayNumber}',
              p.title ?? '',
              p.location ?? '',
              p.steps,
            ))
        .toList();
  }

  List<_DateOption> get _dates {
    final dates = _detail?.dates;
    if (dates == null || dates.isEmpty) return _sampleDates;
    final priceLabel = widget.trip.price;
    return dates.map((d) {
      final date = DateTime.tryParse(d.departureDate);
      final month = date != null ? _monthShort[date.month] : '';
      final day = date != null ? '${date.day}'.padLeft(2, '0') : '';
      return _DateOption(month, day, priceLabel);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.trip;
    final program = _program;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildImageHeader(t),
                  _buildTitleBlock(t),
                  _section(
                    icon: FontAwesomeIcons.route,
                    title: tr('trip.detail.section_route'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        CardRouteRow(trip: t),
                        // Saudi trips: Madinah day visit vs overnight stay.
                        // 2026-11-27: no type chosen but Madinah days → overnight.
                        if (_detail?.madinahStay != null ||
                            (_detail?.madinahDays ?? 0) > 0) ...[
                          const SizedBox(height: 10),
                          Row(children: [
                            const FaIcon(FontAwesomeIcons.mosque,
                                size: 13, color: AppColors.brand),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                  (_detail!.madinahStay ?? 'overnight') == 'visit'
                                      ? tr('trip.detail.madinah_visit')
                                      : tr('trip.detail.madinah_stay').replaceAll(
                                          ':n', '${_detail!.madinahDays}'),
                                  style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.text)),
                            ),
                          ]),
                        ],
                        if (_detail?.busType != null) ...[
                          const SizedBox(height: 8),
                          Row(children: [
                            const FaIcon(FontAwesomeIcons.bus,
                                size: 13, color: AppColors.brand),
                            const SizedBox(width: 8),
                            Text(
                                tr('trip.detail.bus_type')
                                    .replaceAll(':n', _detail!.busType!),
                                style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.text)),
                          ]),
                        ],
                      ],
                    ),
                  ),
                  if ((_detail?.videos ?? const []).isNotEmpty ||
                      (_detail?.images ?? const []).length > 1)
                    _section(
                      icon: FontAwesomeIcons.photoFilm,
                      title: tr('trip.detail.section_media'),
                      // 2026-11-30: square tiles side by side (3 per row);
                      // tap opens the video full screen.
                      child: TripMediaGrid(
                          images: _detail?.images ?? const [],
                          videos: _detail!.videos,
                          poster: (_detail?.images ?? const []).isNotEmpty ? _detail!.images!.first : null),
                    ),
                  // 2026-12-27: «معتمرون شكروا المكتب», published by the office
                  if ((_detail?.thanksImages ?? const []).isNotEmpty || (_detail?.thanksVideos ?? const []).isNotEmpty)
                    _section(
                      icon: FontAwesomeIcons.heart,
                      title: tr('trip.detail.section_thanks'),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(tr('trip.detail.thanks_note'), style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                        const SizedBox(height: 10),
                        TripMediaGrid(images: _detail!.thanksImages, videos: _detail!.thanksVideos),
                      ]),
                    ),
                  if (!_seat && (_detail?.hotels ?? const []).isNotEmpty)
                    _section(
                      icon: FontAwesomeIcons.hotel,
                      title: tr('trip.detail.section_hotels'),
                      child: Column(children: [
                        for (final h in _detail!.hotels) _hotelCard(h),
                      ]),
                    ),
                  if (!_seat)
                  _section(
                    icon: FontAwesomeIcons.solidStar,
                    title: tr('trip.detail.section_features'),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final f in t.feats)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: AppColors.brandSoft,
                              border: Border.all(color: AppColors.brandLine),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child:
                                Row(mainAxisSize: MainAxisSize.min, children: [
                              const FaIcon(FontAwesomeIcons.circleCheck,
                                  size: 12, color: AppColors.brand),
                              const SizedBox(width: 5),
                              Text(tr(f),
                                  style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.text)),
                            ]),
                          ),
                      ],
                    ),
                  ),
                  _section(
                    icon: FontAwesomeIcons.circleInfo,
                    title: tr('trip.detail.section_details'),
                    child: Column(children: [
                      // Without a hotel name the model falls back to the
                      // company name — don't present that as the hotel.
                      if (!_seat && t.hotel.isNotEmpty && t.hotel != t.provider)
                        _infoRow(FontAwesomeIcons.solidBuilding,
                            tr('trip.detail.label_hotel'), tr(t.hotel)),
                      _infoRow(FontAwesomeIcons.locationDot,
                          tr('trip.detail.label_location'), tr(t.dest)),
                      _infoRow(FontAwesomeIcons.solidCalendar,
                          tr('trip.detail.label_trip_date'), tr(t.date)),
                      if (_goTimes.isNotEmpty)
                        _infoRow(FontAwesomeIcons.bus,
                            tr('trip.card.departs'), _goTimes),
                      if (_backTimes.isNotEmpty)
                        _infoRow(FontAwesomeIcons.clockRotateLeft,
                            tr('trip.card.back_makkah'), _backTimes),
                      if (!_seat)
                      _infoRow(FontAwesomeIcons.solidClock,
                          tr('trip.detail.label_duration'),
                          '${t.days} ${tr('trip.days.unit')}'),
                      _infoRow(FontAwesomeIcons.users, tr('trip.filter.type'),
                          tr(t.type),
                          isLast: true),
                    ]),
                  ),
                  _section(
                    icon: FontAwesomeIcons.solidBuilding,
                    title: tr('trip.detail.section_office'),
                    child: _officeRow(t),
                  ),
                  // Sections with no real data are hidden instead of
                  // showing made-up sample dates/prices or itinerary.
                  if (!_usingSampleDates)
                  _section(
                    icon: FontAwesomeIcons.solidCalendar,
                    title: tr('trip.detail.section_dates'),
                    sample: _usingSampleDates,
                    child: _loadingDetail ? _miniLoader() : _buildDatesScroll(),
                  ),
                  if (!_seat && !_usingSampleProgram)
                  _section(
                    icon: FontAwesomeIcons.solidMap,
                    title: tr('trip.detail.section_itinerary'),
                    sample: _usingSampleProgram,
                    child: _loadingDetail
                        ? _miniLoader()
                        : Column(children: [
                            for (final p in program) _progItem(p, t.isGreen)
                          ]),
                  ),
                  // 2026-12-01: one-way prices are the last thing on the page.
                  if (!_seat && (_detail?.priceGoOnly != null || _detail?.priceReturnOnly != null))
                    _section(
                      icon: FontAwesomeIcons.bus,
                      title: tr('trip.detail.one_way_title'),
                      child: Column(children: [
                        if (_detail!.priceGoOnly != null)
                          _oneWayRow(tr('trip.detail.one_way_go'), _detail!.priceGoOnly!, _detail!.currency),
                        if (_detail!.priceReturnOnly != null)
                          _oneWayRow(tr('trip.detail.one_way_back'), _detail!.priceReturnOnly!, _detail!.currency),
                      ]),
                    ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
          _stickyBottom(t),
        ],
      ),
    );
  }

  Widget _miniLoader() => const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(
            child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2))),
      );

  /// Card photo first (already cached), then every trip photo from the detail call.
  List<String> _headerImages(Trip t) {
    final out = <String>[];
    void add(String? u) {
      if (u != null && u.isNotEmpty && !out.contains(u)) out.add(u);
    }
    add(t.networkImage);
    for (final u in _detail?.images ?? const <String>[]) {
      add(u);
    }
    return out;
  }

  int _headerIndex = 0;

  /// 2026-11-27: like the website — every photo shown WHOLE (contain) over a
  /// blurred copy of itself, swipeable, tap = full screen with zoom.
  /// 2026-11-30: decoded at screen size (the sharp copy) or tiny (the blurred
  /// backdrop) instead of full resolution twice per photo — phones ran out of
  /// image memory and later slides stayed grey.
  Widget _headerPhoto(String url, {required bool contain}) => CachedNetworkImage(
        imageUrl: url,
        memCacheWidth: contain ? 1080 : 96,
        fit: contain ? BoxFit.contain : BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        fadeInDuration: const Duration(milliseconds: 120),
        fadeOutDuration: Duration.zero,
        placeholder: (_, __) => const ColoredBox(color: Color(0xFFE5E7EB)),
        errorWidget: (_, __, ___) => const ColoredBox(color: Color(0xFFE5E7EB)),
      );

  /// Hotel card: picture, name, city, stars; tap → its page on the site.
  Widget _hotelCard(TripHotel h) {
    final city = h.city == 'makkah'
        ? tr('trip.detail.hotel_city_makkah')
        : h.city == 'madinah'
            ? tr('trip.detail.hotel_city_madinah')
            : null;
    final sub = [
      if (city != null) city,
      if ((h.stars ?? 0) > 0) '★' * h.stars!.clamp(1, 5),
      if ((h.distanceHaram ?? '').isNotEmpty) h.distanceHaram!,
    ].join(' · ');
    const grey = ColoredBox(
        color: Color(0xFFE5E7EB),
        child: Center(child: FaIcon(FontAwesomeIcons.hotel, size: 20, color: AppColors.muted)));
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppColors.bg,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          // 2026-11-30: the hotel's own page inside the app (was a web view).
          onTap: hotelPageIdFromUrl(h.url) == null
              ? null
              : () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => HotelScreen(
                      hotelId: hotelPageIdFromUrl(h.url)!,
                      fallbackName: h.name,
                      fallbackImage: h.image))),
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.border),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: SizedBox(
                  width: 78,
                  height: 62,
                  child: h.image != null
                      ? CachedNetworkImage(
                          imageUrl: h.image!,
                          fit: BoxFit.cover,
                          placeholder: (_, __) => const ColoredBox(color: Color(0xFFE5E7EB)),
                          errorWidget: (_, __, ___) => grey,
                        )
                      : grey,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(h.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.text)),
                  if (sub.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(sub, style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
                    ),
                  if (hotelPageIdFromUrl(h.url) != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(tr('trip.detail.hotel_open'),
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.green)),
                    ),
                ]),
              ),
              if (hotelPageIdFromUrl(h.url) != null)
                FaIcon(
                    Directionality.of(context) == TextDirection.rtl
                        ? FontAwesomeIcons.chevronLeft
                        : FontAwesomeIcons.chevronRight,
                    size: 13,
                    color: AppColors.muted),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _buildImageHeader(Trip t) {
    final imgs = _headerImages(t);
    return SizedBox(
      height: 300 + MediaQuery.of(context).padding.top,
      child: Stack(
        fit: StackFit.expand,
        children: [
          imgs.isNotEmpty
              ? PageView.builder(
                  itemCount: imgs.length,
                  onPageChanged: (i) => setState(() => _headerIndex = i),
                  itemBuilder: (_, i) => GestureDetector(
                    onTap: () => openTripImages(context, imgs, i),
                    child: Stack(fit: StackFit.expand, children: [
                      ClipRect(
                        child: ImageFiltered(
                          imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                          child: _headerPhoto(imgs[i], contain: false),
                        ),
                      ),
                      const ColoredBox(color: Color(0x33000000)),
                      _headerPhoto(imgs[i], contain: true),
                    ]),
                  ),
                )
              : Container(
                  decoration: BoxDecoration(gradient: t.bg),
                  alignment: Alignment.center,
                  child: Text(t.emoji, style: const TextStyle(fontSize: 80)),
                ),
          IgnorePointer(
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    stops: [0, 0.35],
                    colors: [Color(0x99000000), Colors.transparent]),
              ),
            ),
          ),
          if (imgs.length > 1)
            PositionedDirectional(
              bottom: 30,
              end: 14,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                      color: Colors.black54, borderRadius: BorderRadius.circular(20)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const FaIcon(FontAwesomeIcons.solidImage, size: 10, color: Colors.white),
                    const SizedBox(width: 5),
                    Text('${_headerIndex.clamp(0, imgs.length - 1) + 1} / ${imgs.length}',
                        style: const TextStyle(
                            color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            ),
          PositionedDirectional(
            top: MediaQuery.of(context).padding.top + 10,
            start: 14,
            child: _circleBtn(
                Directionality.of(context) == TextDirection.rtl
                    ? FontAwesomeIcons.arrowRight
                    : FontAwesomeIcons.arrowLeft,
                () => Navigator.of(context).maybePop()),
          ),
          PositionedDirectional(
            top: MediaQuery.of(context).padding.top + 10,
            end: 14,
            child: _circleBtn(
              FontAwesomeIcons.solidHeart,
              _toggleSaved,
              color: _saved ? const Color(0xFFE84040) : Colors.white,
            ),
          ),
          PositionedDirectional(
            top: MediaQuery.of(context).padding.top + 10,
            end: 62,
            child: _circleBtn(
              FontAwesomeIcons.scaleBalanced,
              _toggleCompared,
              color: _compared ? const Color(0xFFB8892F) : Colors.white,
            ),
          ),
          if (t.apiId != null)
            PositionedDirectional(
              top: MediaQuery.of(context).padding.top + 10,
              end: 110,
              child: Builder(
                builder: (btnContext) => _circleBtn(
                  FontAwesomeIcons.shareNodes,
                  () => _shareTrip(t, btnContext),
                ),
              ),
            ),
          if (t.vip || t.premium)
            PositionedDirectional(
              top: MediaQuery.of(context).padding.top + 56,
              end: 14,
              child: Builder(builder: (context) {
                final tier = TripTierStyle.of(vip: t.vip, premium: t.premium);
                return Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                      gradient: tier.gradient,
                      borderRadius: BorderRadius.circular(20)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    FaIcon(tier.badgeIcon!, size: 9, color: Colors.white),
                    const SizedBox(width: 3),
                    Text(tr(tier.badgeLabelKey!),
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w800)),
                  ]),
                );
              }),
            ),
        ],
      ),
    );
  }

  /// Opens the phone's share sheet (WhatsApp, messages, copy link…) with
  /// the trip's name, price and its page on omraway.com — in the app's
  /// current language, so the link opens the same trip on the website.
  Future<void> _shareTrip(Trip t, BuildContext btnContext) async {
    final lang = LocaleState.locale.value.languageCode;
    final link = 'https://omraway.com/$lang/trip/umrah/${t.apiId}';
    final title = tr(t.title);
    final price = t.price.trim();
    final text = [title, if (price.isNotEmpty) price, link].join('\n');
    // iPad needs an anchor rectangle for the share popover.
    final box = btnContext.findRenderObject() as RenderBox?;
    final origin = box != null && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
    try {
      await SharePlus.instance.share(ShareParams(
        text: text,
        subject: title,
        sharePositionOrigin: origin,
      ));
    } catch (_) {
      if (mounted) showAppToast(context, link);
    }
  }

  Widget _circleBtn(FaIconData icon, VoidCallback onTap,
      {Color color = Colors.white}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.4), shape: BoxShape.circle),
        alignment: Alignment.center,
        child: FaIcon(icon, size: 16, color: color),
      ),
    );
  }

  /// 2026-11-30 redesign: rounded card pulled up over the photos — title,
  /// hotel, then quick-fact tiles (duration, type, date, hotel stars).
  Widget _buildTitleBlock(Trip t) {
    final facts = <(FaIconData, String, String)>[
      if (_seat)
        (FontAwesomeIcons.bus, _ar ? 'مقعد باص' : 'Bus seat', _ar ? 'بدون فندق' : 'No hotel')
      else
        (FontAwesomeIcons.solidClock, tr('trip.detail.days_short'), '${tr(t.days)} ${tr('trip.days.unit')}'),
      (FontAwesomeIcons.users, tr('trip.detail.type_short'), tr(t.type)),
      (FontAwesomeIcons.solidCalendar, tr('trip.detail.label_trip_date'), tr(t.date)),
      if (!_seat && t.stars.trim().isNotEmpty)
        (FontAwesomeIcons.hotel, tr('trip.detail.stars_short'), t.stars),
    ];
    return Transform.translate(
      offset: const Offset(0, -20),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 12),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        decoration: _cardDeco(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(RoomBadge.title(tr(t.title), bedLabel: t.bedLabel),
                style: const TextStyle(
                    fontSize: 19,
                    height: 1.35,
                    fontWeight: FontWeight.w900,
                    color: AppColors.text)),
            if (!_seat && t.hotel.isNotEmpty && t.hotel != t.provider) ...[
              const SizedBox(height: 6),
              Row(children: [
                const FaIcon(FontAwesomeIcons.solidBuilding,
                    size: 11, color: AppColors.brand),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(tr(t.hotel),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                ),
              ]),
            ],
            const SizedBox(height: 14),
            Row(children: [
              for (var i = 0; i < facts.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: _factTile(facts[i].$1, facts[i].$2, facts[i].$3)),
              ],
            ]),
            if (_detail?.seasonPrices.isNotEmpty ?? false) ...[
              const SizedBox(height: 14),
              _seasonPrices(_detail!),
            ],
            if (t.bedOptions.length > 1) ...[
              const SizedBox(height: 14),
              BedTypePicker(
                options: t.bedOptions,
                selected: t.beds,
                onPick: (o) => Navigator.of(context).pushReplacement(MaterialPageRoute(
                    builder: (_) => TripDetailScreen(
                        trip: t.withBeds(o), initialDate: widget.initialDate))),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Bus times: from the card, else from the loaded trip record.
  String _busTimes(List<String> Function(Trip) of) {
    var l = of(widget.trip);
    if (l.isEmpty && _detail != null && widget.trip.oneWayLeg == null) {
      l = of(_detail!.toTrip());
    }
    return BusTimes.label(l,
        ar: LocaleState.locale.value.languageCode == 'ar');
  }

  String get _goTimes => _busTimes((t) => t.departureTimes);
  String get _backTimes => _busTimes((t) => t.returnTimes);

  /// 2026-12-25: the office's Ramadan prices, one line per period.
  Widget _seasonPrices(ApiTrip d) {
    final ar = LocaleState.locale.value.languageCode == 'ar';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFBF6E9),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE8DCC0)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(ar ? 'أسعار موسم رمضان' : 'Ramadan season prices',
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.text)),
        for (final s in d.seasonPrices)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
                '${ar ? s.label : '${s.from} – ${s.to}'}: ${s.price.toStringAsFixed(0)} ${d.currency} ${ar ? 'للفرد' : 'per person'}',
                style: const TextStyle(fontSize: 13, height: 1.5, color: AppColors.text)),
          ),
      ]),
    );
  }

  Widget _factTile(FaIconData icon, String label, String value) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.brandSoft,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.brandLine),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          FaIcon(icon, size: 14, color: AppColors.brand),
          const SizedBox(height: 6),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.text)),
          const SizedBox(height: 2),
          Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 10, color: AppColors.muted)),
        ]),
      );

  BoxDecoration _cardDeco() => BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
              color: const Color(0xFF785A1E).withValues(alpha: 0.07),
              blurRadius: 16,
              offset: const Offset(0, 6)),
        ],
      );

  Widget _section(
      {required FaIconData icon,
      required String title,
      required Widget child,
      bool sample = false}) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      padding: const EdgeInsets.all(14),
      decoration: _cardDeco(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                  color: AppColors.brandSoft,
                  borderRadius: BorderRadius.circular(8)),
              alignment: Alignment.center,
              child: FaIcon(icon, size: 13, color: AppColors.brand),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      color: AppColors.text)),
            ),
            if (sample) ...[
              const SizedBox(width: 6),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(20)),
                child: Text(tr('trip.detail.sample_data_badge'),
                    style: const TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFD97706))),
              ),
            ],
          ]),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  /// "مكتب العمرة": the office's 40×40 logo with its name beside it
  /// (first letter when it has no logo).
  Widget _officeRow(Trip t) {
    final name = tr(t.provider);
    final initial = name.trim().isEmpty ? '؟' : name.trim().characters.first;
    final fallback = Container(
      color: AppColors.brandSoft,
      alignment: Alignment.center,
      child: Text(initial,
          style: const TextStyle(
              fontSize: 17, fontWeight: FontWeight.w900, color: AppColors.brand)),
    );
    return Row(children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: 40,
          height: 40,
          child: (t.providerLogo ?? '').isNotEmpty
              ? CachedNetworkImage(
                  imageUrl: t.providerLogo!,
                  fit: BoxFit.cover,
                  placeholder: (_, __) => fallback,
                  errorWidget: (_, __, ___) => fallback,
                )
              : fallback,
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Text(name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.text)),
      ),
    ]);
  }

  Widget _infoRow(FaIconData icon, String label, String value,
      {bool isLast = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: isLast
          ? null
          : const BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Row(
        children: [
          Row(children: [
            FaIcon(icon, size: 12, color: AppColors.blue),
            const SizedBox(width: 5),
            Text(label,
                style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
          const SizedBox(width: 10),
          Expanded(
            child: Text(value,
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text)),
          ),
        ],
      ),
    );
  }

  Widget _buildDatesScroll() {
    final dates = _dates;
    if (dates.isEmpty) {
      return Text(tr('trip.country.no_content_title'),
          style: const TextStyle(fontSize: 12, color: AppColors.muted));
    }
    return HScrollAuto(
      itemCount: dates.length,
      spacing: 8,
      itemBuilder: (context, i) {
        final d = dates[i];
        final selected = i == _selectedDate;
        return GestureDetector(
          onTap: () => setState(() => _selectedDate = i),
          child: Container(
            width: 90,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: selected ? AppColors.blue : AppColors.bg,
              border: Border.all(color: AppColors.blue, width: 1.5),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(tr(d.month),
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: selected ? Colors.white : AppColors.text)),
                Text(d.day,
                    style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: selected ? Colors.white : AppColors.text)),
                Text(tr(d.price),
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: selected ? Colors.white70 : AppColors.green)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _progItem(_ProgStep p, bool isGreen) {
    final isLastDay = p.day.length > 1;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: (isGreen || isLastDay)
                  ? AppColors.greenLight
                  : AppColors.blueLight,
              shape: BoxShape.circle,
              border: Border.all(
                  color:
                      (isGreen || isLastDay) ? AppColors.green : AppColors.blue,
                  width: 2),
            ),
            alignment: Alignment.center,
            child: Text(p.day,
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    color: (isGreen || isLastDay)
                        ? AppColors.green
                        : AppColors.blue)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr(p.title),
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.text)),
                const SizedBox(height: 3),
                Row(children: [
                  const FaIcon(FontAwesomeIcons.locationDot,
                      size: 10, color: AppColors.blue),
                  const SizedBox(width: 4),
                  Expanded(
                      child: Text(tr(p.loc),
                          style: const TextStyle(
                              fontSize: 11, color: AppColors.muted))),
                ]),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 5,
                  runSpacing: 5,
                  children: [
                    for (final a in p.acts)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                            color: AppColors.bg,
                            border: Border.all(color: AppColors.border),
                            borderRadius: BorderRadius.circular(10)),
                        child: Text(tr(a),
                            style: const TextStyle(
                                fontSize: 10, color: AppColors.text)),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 2026-11-30: price on the start side, a wide gold book button on the end.
  Widget _stickyBottom(Trip t) {
    return Container(
      padding: EdgeInsets.fromLTRB(
          16, 10, 16, 10 + MediaQuery.of(context).padding.bottom),
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(top: BorderSide(color: AppColors.border)),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 12,
              offset: const Offset(0, -4))
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    t.roomPersons != null
                        ? (_ar ? 'سعر الغرفة كاملة' : 'Whole room price')
                        : tr('trip.detail.price_from'),
                    style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(tr(t.price),
                      style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: t.accent)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          GestureDetector(
            onTap: _openBooking,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
              decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [
                    AppColors.brandLight,
                    AppColors.brand,
                    AppColors.brandDark
                  ]),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                        color: AppColors.brand.withValues(alpha: 0.35),
                        blurRadius: 12,
                        offset: const Offset(0, 4)),
                  ]),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const FaIcon(FontAwesomeIcons.solidCalendarCheck,
                    size: 14, color: Colors.white),
                const SizedBox(width: 8),
                Text(tr('trip.detail.book_now'),
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w900)),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _oneWayRow(String label, double price, String currency) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Expanded(
            child: Text(label,
                style: const TextStyle(fontSize: 13, color: AppColors.text)),
          ),
          Text('${price.toStringAsFixed(0)} $currency',
              style: const TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.brand)),
        ]),
      );
}
