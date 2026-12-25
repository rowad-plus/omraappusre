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
  const AssistantEntry({super.key, this.margin = const EdgeInsets.fromLTRB(14, 0, 14, 10)});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AssistantStart?>(
      valueListenable: AssistantService.start,
      builder: (context, start, _) {
        if (start == null || LocaleState.locale.value.languageCode != 'ar') {
          return const SizedBox.shrink();
        }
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
                        Text('اسأل رفيق، مساعدك الذكي',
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
