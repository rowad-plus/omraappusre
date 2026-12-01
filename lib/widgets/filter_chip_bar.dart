import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';
import 'h_scroll_auto.dart';

/// Mirrors `.fbar` / `.fchip` — the horizontal filter-chip row under the
/// search bar on the Umrah tab.
class FilterChipBar extends StatelessWidget {
  final List<String> labels;
  final int selected;
  final Color accent;
  final ValueChanged<int> onSelect;

  const FilterChipBar(
      {super.key,
      required this.labels,
      required this.selected,
      required this.onSelect,
      this.accent = AppColors.blue});

  @override
  Widget build(BuildContext context) {
    // 2026-12-01 redesign: chips sit on the page background; the selected
    // one is a gold gradient pill with dark text.
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
      child: HScrollAuto(
        itemCount: labels.length,
        spacing: 8,
        itemBuilder: (context, i) {
          final on = i == selected;
          return GestureDetector(
            onTap: () => onSelect(i),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 7),
              decoration: BoxDecoration(
                gradient: on
                    ? const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFFB78B32), Color(0xFFE6C66F)])
                    : null,
                color: on ? null : Colors.white,
                border: Border.all(
                    color: on ? AppColors.brand : const Color(0xFFE7D7B1)),
                borderRadius: BorderRadius.circular(20),
              ),
              alignment: Alignment.center,
              child: Text(labels[i],
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: on ? const Color(0xFF1A1408) : const Color(0xFF3A2E1A))),
            ),
          );
        },
      ),
    );
  }
}
