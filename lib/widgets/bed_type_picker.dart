import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';
import '../models/trip.dart';

/// Room types of a trip sold per person: one row each, the chosen one marked (2026-12-25).
class BedTypePicker extends StatelessWidget {
  final List<BedOption> options;
  final int? selected;
  final ValueChanged<BedOption> onPick;
  const BedTypePicker({super.key, required this.options, required this.selected, required this.onPick});

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      for (final o in options)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Semantics(
            button: true,
            selected: o.beds == selected,
            child: InkWell(
              onTap: o.beds == selected ? null : () => onPick(o),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                    color: o.beds == selected ? AppColors.brandSoft : Colors.white,
                    border: Border.all(
                        color: o.beds == selected ? AppColors.brand : AppColors.border,
                        width: 1.5),
                    borderRadius: BorderRadius.circular(10)),
                child: Row(children: [
                  Icon(o.beds == selected ? Icons.check_circle : Icons.circle_outlined,
                      size: 18, color: o.beds == selected ? AppColors.brand : AppColors.border),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(o.label,
                        style: const TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.text)),
                  ),
                  const SizedBox(width: 8),
                  Text(o.price,
                      style: const TextStyle(
                          fontSize: 13.5, fontWeight: FontWeight.w900, color: AppColors.brandDark)),
                ]),
              ),
            ),
          ),
        ),
    ]);
  }
}
