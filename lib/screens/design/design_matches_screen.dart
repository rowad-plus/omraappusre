import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/theme/app_colors.dart';
import '../../l10n/translations.dart';
import '../../models/api_trip.dart';
import '../../models/trip.dart';
import '../../widgets/trip_card_gold.dart';
import '../booking/booking_sheet.dart';
import '../trip_detail/trip_detail_screen.dart';

/// 2026-11-30 «صمّم عمرتك»: before the custom request is sent, ready
/// packages close to the design are offered. Pops with `true` when the
/// customer still wants to send the custom request; picking a package calls
/// [onPicked] (recorded for the admin) and opens it.
class DesignMatchesScreen extends StatelessWidget {
  final List<DesignMatch> matches;
  final void Function(int tripId) onPicked;
  const DesignMatchesScreen(
      {super.key, required this.matches, required this.onPicked});

  void _open(BuildContext context, Trip t, {bool book = false}) {
    if (t.apiId != null) onPicked(t.apiId!);
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => book ? BookingSheet(trip: t) : TripDetailScreen(trip: t)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Column(children: [
          // header
          Container(
            padding: const EdgeInsets.fromLTRB(8, 6, 16, 16),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.white, AppColors.brandSoft]),
              border: Border(bottom: BorderSide(color: AppColors.brandLine)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: Icon(
                    Directionality.of(context) == TextDirection.rtl
                        ? Icons.arrow_forward_rounded
                        : Icons.arrow_back_rounded,
                    color: AppColors.text),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 8),
                child: Row(children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: const BoxDecoration(
                        gradient: LinearGradient(
                            colors: [AppColors.brandLight, AppColors.brand]),
                        shape: BoxShape.circle),
                    alignment: Alignment.center,
                    child: const FaIcon(FontAwesomeIcons.wandMagicSparkles,
                        size: 17, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('design.match.title'),
                              style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.text,
                                  height: 1.35)),
                          const SizedBox(height: 3),
                          Text(tr('design.match.sub'),
                              style: const TextStyle(
                                  fontSize: 12.5, color: AppColors.muted, height: 1.4)),
                        ]),
                  ),
                ]),
              ),
            ]),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
              children: [
                for (final m in matches)
                  Builder(builder: (_) {
                    final t = m.trip.toTrip();
                    return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (m.reasons.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Wrap(spacing: 6, runSpacing: 6, children: [
                                for (final r in m.reasons)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 9, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: AppColors.brandSoft,
                                      border: Border.all(color: AppColors.brandLine),
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                                      const FaIcon(FontAwesomeIcons.circleCheck,
                                          size: 10, color: AppColors.brand),
                                      const SizedBox(width: 5),
                                      Text(r,
                                          style: const TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.brandDark)),
                                    ]),
                                  ),
                              ]),
                            ),
                          TripCardGold(
                            trip: t,
                            onTap: () => _open(context, t),
                            onBook: () => _open(context, t, book: true),
                          ),
                        ]);
                  }),
              ],
            ),
          ),
          // still send the custom request
          Container(
            padding: EdgeInsets.fromLTRB(
                14, 10, 14, 10 + MediaQuery.of(context).padding.bottom),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            child: OutlinedButton.icon(
              onPressed: () => Navigator.of(context).pop(true),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.brandDark,
                side: const BorderSide(color: AppColors.brand, width: 1.5),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              icon: const FaIcon(FontAwesomeIcons.paperPlane, size: 14),
              label: Text(tr('design.match.send_custom'),
                  style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900)),
            ),
          ),
        ]),
      ),
    );
  }
}
