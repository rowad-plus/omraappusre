import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_colors.dart';
import '../l10n/translations.dart';
import '../state/app_state.dart';

/// office-commission-20261204: «هل تم الحجز مع المكتب؟» for a booking left unpaid.
/// Shown as a popup when the app opens, when the notification is tapped, and from «تتبع العمرة».
/// Returns true when the pilgrim answered (yes or no).
Future<bool> showOfficeCheckDialog(BuildContext context, Map<String, dynamic> item) async {
  final answered = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _OfficeCheckDialog(item: item),
  );
  return answered == true;
}

/// Asks about every waiting booking once per app session (called after login / on open).
bool _askedThisSession = false;
Future<void> askPendingOfficeChecks(BuildContext context) async {
  if (_askedThisSession) return;
  final state = context.read<AppState>();
  if (!state.isLoggedIn) return;
  _askedThisSession = true;
  final items = await state.fetchOfficeChecks();
  for (final it in items.take(3)) {
    if (!context.mounted) return;
    await showOfficeCheckDialog(context, it);
  }
}

/// Opens the question for one booking (notification tap). False when nothing waits for it.
Future<bool> openOfficeCheckFor(BuildContext context, int bookingId) async {
  final items = await context.read<AppState>().fetchOfficeChecks();
  final it = items.where((e) => e['booking_id'] == bookingId).firstOrNull;
  if (it == null || !context.mounted) return false;
  await showOfficeCheckDialog(context, it);
  return true;
}

class _OfficeCheckDialog extends StatefulWidget {
  final Map<String, dynamic> item;
  const _OfficeCheckDialog({required this.item});

  @override
  State<_OfficeCheckDialog> createState() => _OfficeCheckDialogState();
}

class _OfficeCheckDialogState extends State<_OfficeCheckDialog> {
  bool _busy = false;

  Future<void> _answer(bool yes) async {
    setState(() => _busy = true);
    final msg = await context.read<AppState>().answerOfficeCheck(widget.item['booking_id'] as int, yes);
    if (!mounted) return;
    Navigator.of(context).pop(msg != null);
    if (msg != null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    final total = (it['total'] as num?)?.toStringAsFixed(0) ?? '';
    final line = [
      '${it['ref'] ?? ''}',
      if ('${it['trip_title'] ?? ''}'.isNotEmpty) '${it['trip_title']}',
      if ('${it['date'] ?? ''}'.isNotEmpty) '${it['date']}',
      if (total.isNotEmpty) '$total ${it['currency'] ?? ''}',
    ].join(' · ');
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 6),
      title: Row(children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: AppColors.brand.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
          alignment: Alignment.center,
          child: const Icon(Icons.handshake_outlined, color: AppColors.brand),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(tr('office_check.title'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
      ]),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${it['question'] ?? tr('office_check.title')}',
              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, height: 1.5)),
          const SizedBox(height: 8),
          Text(line, style: const TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.5)),
          const SizedBox(height: 8),
          Text(tr('office_check.hint'), style: const TextStyle(fontSize: 12, color: AppColors.muted, height: 1.5)),
        ],
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      actions: _busy
          ? [const Padding(padding: EdgeInsets.all(8), child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)))]
          : [
              TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('office_check.later'))),
              OutlinedButton(onPressed: () => _answer(false), child: Text(tr('office_check.no'))),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.brand, foregroundColor: Colors.white),
                onPressed: () => _answer(true),
                child: Text(tr('office_check.yes')),
              ),
            ],
    );
  }
}
