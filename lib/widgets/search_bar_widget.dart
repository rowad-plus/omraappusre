import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart' as intl;
import '../core/theme/app_colors.dart';
import '../l10n/translations.dart';
import '../state/locale_state.dart';
import 'instant_date_picker.dart';

/// Umrah trip types offered in the search bar, as the API's `trip_type`
/// values — same choices as the website's `/umrah` search dropdown.
const kUmrahSearchTypes = ['economy', 'premium', 'vip'];

/// Mirrors `.srch` — trip-type dropdown + date picker + go button.
class SearchBarWidget extends StatefulWidget {
  final FaIconData destIcon;
  final Color accent;
  final String? hint;
  /// Called with the picked date and trip type (null for either means
  /// "any") — the free-text field this replaced was never sent anywhere.
  final void Function(DateTime? date, String? type)? onGo;

  const SearchBarWidget({
    super.key,
    this.destIcon = FontAwesomeIcons.locationDot,
    this.accent = AppColors.blue,
    this.hint,
    this.onGo,
  });

  @override
  State<SearchBarWidget> createState() => _SearchBarWidgetState();
}

class _SearchBarWidgetState extends State<SearchBarWidget> {
  DateTime? _date;
  String? _type;

  static String _typeLabel(String? type) => switch (type) {
        'economy' => tr('trip.filter.chip_economy'),
        'premium' => tr('trip.filter.chip_golden'),
        'vip' => 'VIP',
        _ => tr('filter.all'),
      };

  Future<void> _pickDate() async {
    final picked = await showInstantDatePicker(
      context: context,
      title: tr('search.pick_date'),
      initialDate: DateTime.now(),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 730)),
    );
    if (picked != null) setState(() => _date = picked);
  }

  /// Small gold-tinted circle behind a field icon.
  Widget _iconBadge(FaIconData icon) => Container(
        width: 28,
        height: 28,
        decoration: const BoxDecoration(
            color: AppColors.brandSoft, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: FaIcon(icon, size: 12, color: AppColors.brand),
      );

  @override
  Widget build(BuildContext context) {
    final dateLabel = _date == null
        ? tr('search.pick_date')
        : intl.DateFormat('d MMM yyyy', LocaleState.locale.value.languageCode)
            .format(_date!);
    // 2026-11-30: same one-row layout as before, luxury styling — gold
    // band, white pill with a gold edge and soft shadow, gold gradient button.
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFFFFF), AppColors.brandSoft],
        ),
        border: Border(bottom: BorderSide(color: AppColors.brandLine)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 50,
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: AppColors.brandLine, width: 1.5),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                      color: const Color(0xFF785A1E).withValues(alpha: 0.10),
                      blurRadius: 14,
                      offset: const Offset(0, 5)),
                ],
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsetsDirectional.fromSTEB(8, 0, 10, 0),
                      decoration: const BoxDecoration(
                        border: BorderDirectional(
                            end: BorderSide(color: AppColors.brandLine)),
                      ),
                      child: Row(
                        children: [
                          _iconBadge(widget.destIcon),
                          const SizedBox(width: 8),
                          Expanded(
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String?>(
                                value: _type,
                                isDense: true,
                                isExpanded: true,
                                icon: const Icon(Icons.keyboard_arrow_down_rounded,
                                    size: 20, color: AppColors.brand),
                                style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.text),
                                dropdownColor: Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                items: [
                                  for (final t in [null, ...kUmrahSearchTypes])
                                    DropdownMenuItem<String?>(
                                      value: t,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 5),
                                        child: Text(_typeLabel(t)),
                                      ),
                                    ),
                                ],
                                selectedItemBuilder: (_) => [
                                  for (final t in [null, ...kUmrahSearchTypes])
                                    Align(
                                      alignment: AlignmentDirectional.centerStart,
                                      child: Text(_typeLabel(t)),
                                    ),
                                ],
                                onChanged: (v) => setState(() => _type = v),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: _pickDate,
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _iconBadge(FontAwesomeIcons.solidCalendar),
                          const SizedBox(width: 7),
                          Text(dateLabel,
                              style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: _date == null ? FontWeight.w600 : FontWeight.w800,
                                  color: _date == null ? AppColors.muted : AppColors.text)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 9),
          GestureDetector(
            onTap: widget.onGo == null ? null : () => widget.onGo!(_date, _type),
            child: Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [AppColors.brandLight, AppColors.brand, AppColors.brandDark],
                ),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                      color: AppColors.brand.withValues(alpha: 0.40),
                      blurRadius: 12,
                      offset: const Offset(0, 5)),
                ],
              ),
              alignment: Alignment.center,
              child: const FaIcon(FontAwesomeIcons.magnifyingGlass,
                  size: 17, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}
