import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../core/theme/app_colors.dart';
import '../screens/assistant/assistant_screen.dart';
import '../services/assistant_service.dart';
import '../state/locale_state.dart';

/// «اسأل رفيق» strip on the home and search pages. Nothing is drawn
/// while the server keeps the assistant closed, or in languages it can't speak yet.
class AssistantEntry extends StatelessWidget {
  final EdgeInsets margin;
  /// The home page: the full banner with ready questions, same words as omraway.com.
  final bool banner;
  const AssistantEntry({super.key, this.margin = const EdgeInsets.fromLTRB(14, 0, 14, 10), this.banner = false});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AssistantStart?>(
      valueListenable: AssistantService.start,
      builder: (context, start, _) {
        if (start == null || LocaleState.locale.value.languageCode != 'ar') {
          return const SizedBox.shrink();
        }
        if (banner) return Padding(padding: margin, child: _Banner(start));
        return Padding(
          padding: margin,
          child: Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: const BorderSide(color: Color(0xFFE7D7B1))),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const AssistantScreen())),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                        gradient: AppColors.greenGradient, shape: BoxShape.circle),
                    child: const FaIcon(FontAwesomeIcons.solidComments,
                        size: 16, color: Colors.white),
                  ),
                  const SizedBox(width: 11),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('رفيق المساعد الذكي',
                            style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: AppColors.text)),
                        Text('اكتب طلبك بكلامك العادي، ويلقى لك الرحلة',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const FaIcon(FontAwesomeIcons.chevronLeft,
                      size: 13, color: AppColors.brand),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Banner extends StatelessWidget {
  final AssistantStart start;
  const _Banner(this.start);

  static void _open(BuildContext context, [Map<String, dynamic>? ask]) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => AssistantScreen(ask: ask)));

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFE7D7B1), width: 1.4)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              width: 48,
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(gradient: AppColors.greenGradient, borderRadius: BorderRadius.circular(14)),
              child: const FaIcon(FontAwesomeIcons.solidComments, size: 20, color: Colors.white),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('رفيق المساعد الذكي',
                    style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: AppColors.text)),
                SizedBox(height: 2),
                Text('اكتب له مدينتك وموعدك وعددكم، ويرشّح لك رحلة العمرة المناسبة ويحجزها معك.',
                    style: TextStyle(fontSize: 13, height: 1.5, color: AppColors.muted)),
              ]),
            ),
          ]),
          if (start.starters.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: start.starters.length.clamp(0, 5),
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, i) => OutlinedButton(
                  onPressed: () => _open(context, start.starters[i]),
                  style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.text,
                      side: const BorderSide(color: Color(0xFFE7D7B1)),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                  child: Text('${start.starters[i]['label']}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          FilledButton(
            onPressed: () => _open(context),
            style: FilledButton.styleFrom(
                backgroundColor: AppColors.brandDark,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(46),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            child: const Text('اسأل رفيق', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          ),
        ]),
      );
}
