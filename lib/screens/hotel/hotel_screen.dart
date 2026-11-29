import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/theme/app_colors.dart';
import '../../l10n/translations.dart';
import '../../models/api_hotel.dart';
import '../../models/trip.dart';
import '../../state/app_state.dart';
import '../../widgets/trip_card_gold.dart';
import '../../widgets/trip_media_grid.dart';
import '../booking/booking_sheet.dart';
import '../company/company_profile_screen.dart';
import '../trip_detail/trip_detail_screen.dart';

/// 2026-11-30: hotel page inside the app (used to be the website in a web
/// view): photos slider, facts, photos & videos as squares, the hotel's
/// bookable trips as normal cards, companies, location, other hotels.
class HotelScreen extends StatefulWidget {
  final int hotelId;
  final String? fallbackName;
  final String? fallbackImage;
  const HotelScreen(
      {super.key, required this.hotelId, this.fallbackName, this.fallbackImage});

  @override
  State<HotelScreen> createState() => _HotelScreenState();
}

class _HotelScreenState extends State<HotelScreen> {
  ApiHotelPage? _h;
  bool _loading = true;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final h = await context.read<AppState>().fetchHotelPage(widget.hotelId);
    if (!mounted) return;
    setState(() {
      _h = h;
      _loading = false;
    });
  }

  String get _title {
    final n = _h?.name ?? widget.fallbackName ?? tr('hotel.title');
    return n;
  }

  @override
  Widget build(BuildContext context) {
    final h = _h;
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: _loading && h == null
          ? Column(children: [
              _header(const []),
              const Expanded(
                  child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
            ])
          : h == null
              ? Column(children: [
                  _header(const []),
                  Expanded(child: _error()),
                ])
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [
                      _header(h.photos),
                      _titleCard(h),
                      if (h.photos.isNotEmpty || h.videos.isNotEmpty)
                        _card(
                          icon: FontAwesomeIcons.images,
                          title: tr('hotel.media'),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              TripMediaGrid(
                                  images: h.photos,
                                  videos: h.videos,
                                  poster: h.photos.isNotEmpty ? h.photos.first : null),
                              if (h.photoCredit.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Text(
                                      '${tr('hotel.photo_credit')} · ${h.photoCredit.join('، ')}',
                                      style: const TextStyle(
                                          fontSize: 10.5, color: AppColors.muted)),
                                ),
                            ],
                          ),
                        ),
                      _card(
                        icon: FontAwesomeIcons.kaaba,
                        title: tr('hotel.trips_title'),
                        child: h.trips.isEmpty
                            ? Text(tr('hotel.no_trips'),
                                style: const TextStyle(
                                    fontSize: 13, color: AppColors.muted))
                            : Column(children: [
                                for (final a in h.trips)
                                  Builder(builder: (_) {
                                    final t = a.toTrip();
                                    return TripCardGold(
                                      trip: t,
                                      onTap: () => _openTrip(t),
                                      onBook: () => _openBooking(t),
                                    );
                                  }),
                              ]),
                      ),
                      if (h.companies.isNotEmpty)
                        _card(
                          icon: FontAwesomeIcons.solidBuilding,
                          title: tr('hotel.companies'),
                          child: Wrap(spacing: 8, runSpacing: 8, children: [
                            for (final c in h.companies) _companyChip(c),
                          ]),
                        ),
                      if (h.lat != null && h.lng != null || (h.mapsUrl ?? '').isNotEmpty)
                        _card(
                          icon: FontAwesomeIcons.mapLocationDot,
                          title: tr('hotel.location'),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if ((h.address ?? '').isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Text(h.address!,
                                      style: const TextStyle(
                                          fontSize: 13, color: AppColors.text, height: 1.5)),
                                ),
                              OutlinedButton.icon(
                                onPressed: () => _openMaps(h),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.brandDark,
                                  side: const BorderSide(color: AppColors.brandLine, width: 1.5),
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12)),
                                ),
                                icon: const FaIcon(FontAwesomeIcons.locationArrow, size: 14),
                                label: Text(tr('hotel.open_maps'),
                                    style: const TextStyle(fontWeight: FontWeight.w800)),
                              ),
                            ],
                          ),
                        ),
                      if (h.others.isNotEmpty)
                        _card(
                          icon: FontAwesomeIcons.hotel,
                          title: tr('hotel.others'),
                          padBody: false,
                          child: SizedBox(
                            height: 168,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              itemCount: h.others.length,
                              separatorBuilder: (_, __) => const SizedBox(width: 10),
                              itemBuilder: (_, i) => _otherHotel(h.others[i]),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
    );
  }

  // ── header: swipeable photos (whole photo over a blurred copy) ──────────
  Widget _header(List<String> photos) {
    final imgs = photos.isNotEmpty
        ? photos
        : [if ((widget.fallbackImage ?? '').isNotEmpty) widget.fallbackImage!];
    final top = MediaQuery.of(context).padding.top;
    return SizedBox(
      height: 280 + top,
      child: Stack(fit: StackFit.expand, children: [
        if (imgs.isEmpty)
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [AppColors.brandDark, AppColors.brand]),
            ),
            alignment: Alignment.center,
            child: const FaIcon(FontAwesomeIcons.hotel, size: 54, color: Colors.white70),
          )
        else
          PageView.builder(
            itemCount: imgs.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (_, i) => GestureDetector(
              onTap: () => openTripImages(context, imgs, i),
              child: Stack(fit: StackFit.expand, children: [
                ClipRect(
                  child: ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                    child: CachedNetworkImage(
                        imageUrl: imgs[i],
                        memCacheWidth: 96,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => const ColoredBox(color: Color(0xFF2A2116))),
                  ),
                ),
                const ColoredBox(color: Color(0x33000000)),
                CachedNetworkImage(
                  imageUrl: imgs[i],
                  memCacheWidth: 1080,
                  fit: BoxFit.contain,
                  placeholder: (_, __) => const Center(
                      child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white70))),
                  errorWidget: (_, __, ___) => const Center(
                      child: Icon(Icons.broken_image_outlined, color: Colors.white54, size: 36)),
                ),
              ]),
            ),
          ),
        IgnorePointer(
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, 0.3, 0.75, 1],
                  colors: [Color(0x88000000), Colors.transparent, Colors.transparent, Color(0x66000000)]),
            ),
          ),
        ),
        PositionedDirectional(
          top: top + 10,
          start: 14,
          child: _circleBtn(
            Directionality.of(context) == TextDirection.rtl
                ? FontAwesomeIcons.arrowRight
                : FontAwesomeIcons.arrowLeft,
            () => Navigator.of(context).maybePop(),
          ),
        ),
        if (imgs.length > 1)
          PositionedDirectional(
            bottom: 30,
            end: 14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                  color: Colors.black54, borderRadius: BorderRadius.circular(20)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const FaIcon(FontAwesomeIcons.solidImage, size: 10, color: Colors.white),
                const SizedBox(width: 5),
                Text('${_index + 1} / ${imgs.length}',
                    style: const TextStyle(
                        color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
      ]),
    );
  }

  Widget _circleBtn(FaIconData icon, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.4), shape: BoxShape.circle),
          alignment: Alignment.center,
          child: FaIcon(icon, size: 16, color: Colors.white),
        ),
      );

  // ── name + facts, pulled up over the photos ─────────────────────────────
  Widget _titleCard(ApiHotelPage h) {
    final facts = <Widget>[
      if ((h.stars ?? 0) > 0)
        _fact(FontAwesomeIcons.solidStar, '${h.stars} ${tr('hotel.stars')}'),
      if ((h.distanceHaram ?? '').isNotEmpty)
        _fact(FontAwesomeIcons.personWalking, h.distanceHaram!),
      if (h.rating != null)
        _fact(FontAwesomeIcons.solidThumbsUp,
            '${h.rating!.toStringAsFixed(1)}${h.ratings != null ? ' (${h.ratings})' : ''}'),
      if (h.trips.isNotEmpty)
        _fact(FontAwesomeIcons.bus, '${h.trips.length} ${tr('hotel.trips_count')}'),
    ];
    return Transform.translate(
      offset: const Offset(0, -18),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 12),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        decoration: _cardDeco(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_title,
              style: const TextStyle(
                  fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.text, height: 1.35)),
          if ((h.cityName ?? '').isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(children: [
              const FaIcon(FontAwesomeIcons.locationDot, size: 11, color: AppColors.brand),
              const SizedBox(width: 5),
              Text(h.cityName!,
                  style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
            ]),
          ],
          if (facts.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: facts),
          ],
          if (h.minPrice != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.brandSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.brandLine),
              ),
              child: Row(children: [
                Text(tr('trip.detail.price_from'),
                    style: const TextStyle(fontSize: 12.5, color: AppColors.brandDark)),
                const Spacer(),
                Text('${h.minPrice!.toStringAsFixed(0)} ${h.currency ?? ''}',
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.brandDark)),
              ]),
            ),
          ],
        ]),
      ),
    );
  }

  Widget _fact(FaIconData icon, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.bg,
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          FaIcon(icon, size: 11, color: AppColors.brand),
          const SizedBox(width: 6),
          Text(text,
              style: const TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.text)),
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

  Widget _card(
      {required FaIconData icon,
      required String title,
      required Widget child,
      bool padBody = true}) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      padding: EdgeInsets.symmetric(vertical: 14, horizontal: padBody ? 14 : 0),
      decoration: _cardDeco(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: padBody ? 0 : 14),
          child: Row(children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                  color: AppColors.brandSoft, borderRadius: BorderRadius.circular(8)),
              alignment: Alignment.center,
              child: FaIcon(icon, size: 13, color: AppColors.brand),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w900, color: AppColors.text)),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        child,
      ]),
    );
  }

  Widget _companyChip(ApiHotelCompany c) {
    final initial = c.name.trim().isEmpty ? '؟' : c.name.trim().characters.first;
    final fb = Container(
      color: AppColors.brandSoft,
      alignment: Alignment.center,
      child: Text(initial,
          style: const TextStyle(fontWeight: FontWeight.w900, color: AppColors.brand)),
    );
    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => CompanyProfileScreen(companyId: c.id, fallbackName: c.name))),
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(5, 5, 12, 5),
        decoration: BoxDecoration(
          color: AppColors.bg,
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          ClipOval(
            child: SizedBox(
              width: 28,
              height: 28,
              child: (c.logo ?? '').isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: c.logo!,
                      memCacheWidth: 84,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => fb)
                  : fb,
            ),
          ),
          const SizedBox(width: 7),
          Text(c.name,
              style: const TextStyle(
                  fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.text)),
        ]),
      ),
    );
  }

  Widget _otherHotel(ApiHotelBrief o) {
    const grey = ColoredBox(
        color: Color(0xFFE5E7EB),
        child: Center(child: FaIcon(FontAwesomeIcons.hotel, size: 20, color: AppColors.muted)));
    return SizedBox(
      width: 150,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => HotelScreen(
                hotelId: o.id, fallbackName: o.name, fallbackImage: o.image))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 150,
              height: 104,
              child: (o.image ?? '').isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: o.image!,
                      memCacheWidth: 360,
                      fit: BoxFit.cover,
                      placeholder: (_, __) => const ColoredBox(color: Color(0xFFE5E7EB)),
                      errorWidget: (_, __, ___) => grey)
                  : grey,
            ),
          ),
          const SizedBox(height: 6),
          Text(o.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.text)),
          Text(
            [
              if ((o.stars ?? 0) > 0) '★' * o.stars!.clamp(1, 5),
              if ((o.distanceHaram ?? '').isNotEmpty) o.distanceHaram!,
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11, color: AppColors.muted),
          ),
        ]),
      ),
    );
  }

  Widget _error() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const FaIcon(FontAwesomeIcons.hotel, size: 34, color: AppColors.muted),
          const SizedBox(height: 10),
          Text(tr('hotel.load_error'),
              style: const TextStyle(fontSize: 14, color: AppColors.muted)),
          const SizedBox(height: 10),
          TextButton(onPressed: _load, child: Text(tr('hotel.retry'))),
        ]),
      );

  void _openTrip(Trip t) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => TripDetailScreen(trip: t)));

  void _openBooking(Trip t) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => BookingSheet(trip: t)));

  /// The phone's own maps app (not a web view).
  Future<void> _openMaps(ApiHotelPage h) async {
    final uri = h.lat != null && h.lng != null
        ? Uri.parse('https://www.google.com/maps/search/?api=1&query=${h.lat},${h.lng}')
        : Uri.parse(h.mapsUrl!);
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
