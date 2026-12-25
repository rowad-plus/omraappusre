import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../core/bus_times.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/trip_tier_style.dart';
import '../l10n/translations.dart';
import '../state/locale_state.dart';
import '../models/trip.dart';
import 'card_media.dart';
import 'room_badge.dart';

/// Home-page trip card in the gold design shared with omraway.com
/// (`_trip-card-gold.blade.php`): photo on top with the destination chip,
/// tier tag, title, meta line, price + date, and a full-width gold
/// "book your umrah" button.
class TripCardGold extends StatelessWidget {
  final Trip trip;
  final VoidCallback? onTap;
  final VoidCallback? onBook;

  const TripCardGold({super.key, required this.trip, this.onTap, this.onBook});

  static const _goldGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFB78B32), Color(0xFFE6C66F)],
  );

  @override
  Widget build(BuildContext context) {
    // First stop is the departure city; the rest are the destinations.
    final destinations =
        trip.stops.length > 1 ? trip.stops.skip(1).toList() : trip.stops;
    final placeLabel =
        destinations.isNotEmpty ? tr(destinations.first.city) : tr(trip.dest);
    // Departure city ("من الرياض") on the photo, opposite the destination.
    final fromLabel = trip.stops.length > 1 ? tr(trip.stops.first.city) : '';

    // trip.price is "<amount> <currency>", where the currency may be a
    // long name like "Saudi Riyal (SAR)" — show the ISO code when present.
    final rawPrice = tr(trip.price).trim();
    final space = rawPrice.indexOf(' ');
    final amountRaw = space < 0 ? rawPrice : rawPrice.substring(0, space);
    final currencyRaw = space < 0 ? '' : rawPrice.substring(space + 1).trim();
    final code = RegExp(r'\(([A-Za-z]{3})\)').firstMatch(currencyRaw)?.group(1);
    final currency = code ?? currencyRaw;
    final amount = _groupThousands(amountRaw);

    final ar = LocaleState.locale.value.languageCode == 'ar';
    final date = DateTime.tryParse(trip.date);
    final dateLabel = date == null
        ? (trip.date.isEmpty ? null : tr(trip.date))
        : '${date.day}/${date.month}/${date.year}';


    // 2026-12-01 redesign (user-approved mock «ألوان أ مع بطاقة ب»): white
    // frame with the photo inset and rounded, tier crown on the photo, title
    // + gold days pill, meta line, then a soft-gold price box beside a gold
    // «احجز عمرتك» button.
    final style = TripTierStyle.goldOf(vip: trip.vip, premium: trip.premium);
    final accent = style.accent;
    final days = trip.oneWayLeg == null ? _dayNumber(tr(trip.days)) : '';

    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: const Color(0xFFEADBB8)),
          boxShadow: [
            BoxShadow(
                color: const Color(0xFF785A1E).withValues(alpha: 0.10),
                blurRadius: 24,
                offset: const Offset(0, 10)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(19),
              child: SizedBox(
                height: 208,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CardMedia(
                        video: trip.cardVideo,
                        photos: trip.gallery,
                        fallback: _image()),
                    if (trip.vip || trip.premium)
                      PositionedDirectional(
                        top: 12,
                        start: 12,
                        child: _tierBadge(),
                      ),
                    if (fromLabel.isNotEmpty)
                      PositionedDirectional(
                        bottom: 12,
                        start: 12,
                        child: _photoChip(
                          color: const Color(0xF2FFFFFF),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const FaIcon(FontAwesomeIcons.bus,
                                size: 11, color: Color(0xFF1A1408)),
                            const SizedBox(width: 6),
                            Text('${tr('trip.card.from')} $fromLabel',
                                style: const TextStyle(
                                    color: Color(0xFF1A1408),
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800)),
                          ]),
                        ),
                      ),
                    PositionedDirectional(
                      bottom: 12,
                      end: 12,
                      child: _photoChip(
                        color: const Color(0xE60B0B0A),
                        border: AppColors.brand,
                        child: Text(placeLabel,
                            style: const TextStyle(
                                color: Color(0xFFEFD47D),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: Text(
                          RoomBadge.title(tr(trip.title),
              persons: trip.roomPersons, bedLabel: trip.bedLabel),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: AppColors.text,
                              height: 1.4)),
                    ),
                    if (days.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      _daysPill('$days ${tr('trip.days.unit')}'),
                    ],
                  ]),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 14,
                    runSpacing: 4,
                    children: [
                      if (destinations.isNotEmpty)
                        _meta(
                            FontAwesomeIcons.locationDot,
                            destinations.map((s) => tr(s.city)).join(' + '),
                            accent),
                      if (trip.busType != null)
                        _meta(
                            FontAwesomeIcons.bus,
                            tr('trip.card.bus_seats')
                                .replaceAll(':n', trip.busType!),
                            accent),
                      if (trip.departureTimes.isNotEmpty)
                        _meta(
                            FontAwesomeIcons.clock,
                            '${tr('trip.card.departs')} ${BusTimes.label(trip.departureTimes, ar: ar)}',
                            accent),
                      if (trip.returnTimes.isNotEmpty)
                        _meta(
                            FontAwesomeIcons.clockRotateLeft,
                            '${tr('trip.card.back_makkah')} ${BusTimes.label(trip.returnTimes, ar: ar)}',
                            accent),
                      if (trip.provider.isNotEmpty)
                        _meta(FontAwesomeIcons.solidBuilding, tr(trip.provider),
                            accent),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(
                      child: Container(
                        height: 54,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: AppColors.brandSoft,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.brandLine),
                        ),
                        // Amount + currency scale down to fit (currency can be
                        // a long name like «ريال سعودي»); date on a 2nd line.
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Text(amount,
                                      style: const TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.w900,
                                          color: AppColors.brandDark,
                                          height: 1.2)),
                                  if (currency.isNotEmpty) ...[
                                    const SizedBox(width: 4),
                                    Text(currency,
                                        style: const TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.brandDark)),
                                  ],
                                  if (trip.roomPersons != null) ...[
                                    const SizedBox(width: 4),
                                    Text('/ ${tr('trip.room.per_room')}',
                                        style: const TextStyle(
                                            fontSize: 11, color: AppColors.muted)),
                                  ],
                                ],
                              ),
                            ),
                            if (dateLabel != null)
                              Text(dateLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 11,
                                      color: AppColors.muted,
                                      height: 1.3)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    GestureDetector(
                      onTap: onBook,
                      child: Container(
                        height: 54,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: _goldGradient,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.brand),
                          boxShadow: [
                            BoxShadow(
                                color: AppColors.brand.withValues(alpha: 0.25),
                                blurRadius: 10,
                                offset: const Offset(0, 4)),
                          ],
                        ),
                        child: Text(tr('trip.card.book_umrah'),
                            style: const TextStyle(
                                color: Color(0xFF1A1408),
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// VIP: gold crown pill. Premium: espresso pill with gold text.
  Widget _tierBadge() {
    final vip = trip.vip;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        gradient: vip ? _goldGradient : null,
        color: vip ? null : AppColors.tierPremium,
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.22),
              blurRadius: 8,
              offset: const Offset(0, 3)),
        ],
      ),
      child: Text(vip ? '♛ VIP' : tr('trip.filter.chip_golden'),
          style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: vip ? const Color(0xFF1A1408) : const Color(0xFFE6C66F))),
    );
  }

  Widget _photoChip(
          {required Color color, Color? border, required Widget child}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(9),
          border: border == null ? null : Border.all(color: border),
        ),
        child: child,
      );

  /// Trip length as a filled gold pill with a clock (the outlined frame was
  /// rejected in review, 2026-12-01).
  Widget _daysPill(String text) => Container(
        margin: const EdgeInsets.only(top: 2),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          gradient: _goldGradient,
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
                color: AppColors.brand.withValues(alpha: 0.25),
                blurRadius: 8,
                offset: const Offset(0, 3)),
          ],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const FaIcon(FontAwesomeIcons.clock,
              size: 11, color: Color(0xFF1A1408)),
          const SizedBox(width: 5),
          Text(text,
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF1A1408),
                  height: 1.3)),
        ]),
      );

  /// Leading digit run of a resolved days phrase ("٧ أيام" / "7 days").
  String _dayNumber(String resolved) =>
      RegExp(r'[0-9٠-٩]+').firstMatch(resolved)?.group(0) ?? resolved;

  String _groupThousands(String digits) {
    if (!RegExp(r'^\d+$').hasMatch(digits)) return digits;
    return digits.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  }

  Widget _meta(FaIconData icon, String text, Color color) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        FaIcon(icon, size: 11, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ),
      ]);

  Widget _image() {
    const placeholder = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFE9DCC0), Color(0xFFF8F1E1)],
        ),
      ),
      child: Center(
          child:
              FaIcon(FontAwesomeIcons.kaaba, size: 40, color: AppColors.brand)),
    );
    if (trip.networkImage != null) {
      return CachedNetworkImage(
        imageUrl: trip.networkImage!,
        fit: BoxFit.cover,
        fadeInDuration: const Duration(milliseconds: 150),
        placeholder: (_, __) => placeholder,
        errorWidget: (_, __, ___) => placeholder,
      );
    }
    if (trip.imageAsset != null) {
      return Image.asset(trip.imageAsset!, fit: BoxFit.cover);
    }
    return placeholder;
  }
}
