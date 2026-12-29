import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../core/theme/app_colors.dart';
import '../state/app_state.dart';
import '../state/locale_state.dart';
import 'apple_pay_button.dart';

/// Asks which card the customer pays with, showing the total of each choice.
/// Prices and the surcharge percent come from the server
/// (`GET /bookings/{id}/pay/options`). Returns the `payment_method` to send
/// to `/pay`, or null when the customer closed the sheet.
Future<String?> showPayMethodSheet(BuildContext context, PayOptions options) {
  final isIos = defaultTargetPlatform == TargetPlatform.iOS;
  final items = options.items
      .where((o) => o.method == 'tamara' || _isApple(o) || _icons.containsKey(o.method))
      .where((o) => isIos || !_isApple(o))
      .toList();
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_t('title'),
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.text)),
            const SizedBox(height: 12),
            for (final o in items) _tile(context, o, options.currency),
          ],
        ),
      ),
    ),
  );
}

bool _isApple(PayOption o) =>
    o.method == 'apple_pay' || o.method == 'apple_pay_mada';

Widget _tile(BuildContext context, PayOption o, String currency) {
  final pct = o.feePercent == o.feePercent.roundToDouble()
      ? o.feePercent.toStringAsFixed(0)
      : '${o.feePercent}';
  final row = Row(children: [
    if (o.method == 'tamara')
      ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Image.asset('assets/images/tamara.webp',
            width: 44, height: 22, fit: BoxFit.contain),
      )
    else if (!_isApple(o))
      FaIcon(_icons[o.method], size: 20, color: AppColors.blue),
    if (!_isApple(o)) const SizedBox(width: 12),
    Expanded(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(_t(o.method),
            style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.text)),
        const SizedBox(height: 2),
        Text(
            // Tamara: only the final total, never its percent.
            o.method == 'tamara'
                ? _t('installments')
                : o.feePercent > 0
                    ? _t('fee').replaceAll(':p', pct)
                    : _t('noFee'),
            style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
      ]),
    ),
    const SizedBox(width: 8),
    Text('${o.total} $currency',
        style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: AppColors.text)),
  ]);
  void pick() => Navigator.of(context).pop(o.method);
  final box = Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    decoration: BoxDecoration(
        border: Border.all(color: AppColors.border, width: 1.5),
        borderRadius: BorderRadius.circular(12)),
    // Apple Pay: the text only describes the choice, Apple's own button is what is pressed (App Review 4.9).
    child: _isApple(o)
        ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            row,
            const SizedBox(height: 10),
            ApplePayButton(onPressed: pick),
          ])
        : row,
  );
  return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: _isApple(o)
        ? box
        : InkWell(
            onTap: pick, borderRadius: BorderRadius.circular(12), child: box),
  );
}

const _icons = {
  'mada': FontAwesomeIcons.creditCard,
  'visa': FontAwesomeIcons.ccVisa,
};

String _t(String key) {
  final m = _texts[key]!;
  return m[LocaleState.locale.value.languageCode] ?? m['en']!;
}

const _texts = <String, Map<String, String>>{
  'title': {
    'ar': 'اختر وسيلة الدفع',
    'en': 'Choose how to pay',
    'fr': 'Choisissez le moyen de paiement',
    'tr': 'Ödeme yöntemini seçin',
    'id': 'Pilih metode pembayaran',
    'ur': 'ادائیگی کا طریقہ منتخب کریں',
    'ms': 'Pilih kaedah pembayaran',
  },
  'mada': {
    'ar': 'بطاقة مدى',
    'en': 'mada card',
    'fr': 'Carte mada',
    'tr': 'mada kartı',
    'id': 'Kartu mada',
    'ur': 'مدیٰ کارڈ',
    'ms': 'Kad mada',
  },
  'visa': {
    'ar': 'فيزا / ماستركارد',
    'en': 'Visa / Mastercard',
  },
  'apple_pay_mada': {
    'ar': 'أبل باي ببطاقة مدى',
    'en': 'Apple Pay with a mada card',
    'fr': 'Apple Pay avec une carte mada',
    'tr': 'mada kartıyla Apple Pay',
    'id': 'Apple Pay dengan kartu mada',
    'ur': 'مدیٰ کارڈ کے ساتھ Apple Pay',
    'ms': 'Apple Pay dengan kad mada',
  },
  'apple_pay': {
    'ar': 'أبل باي ببطاقة أخرى غير مدى',
    'en': 'Apple Pay with any other card',
    'fr': 'Apple Pay avec une autre carte',
    'tr': 'Başka bir kartla Apple Pay',
    'id': 'Apple Pay dengan kartu lain',
    'ur': 'کسی دوسرے کارڈ کے ساتھ Apple Pay',
    'ms': 'Apple Pay dengan kad lain',
  },
  'tamara': {
    'ar': 'تمارا',
    'en': 'Tamara',
  },
  'installments': {
    'ar': 'قسّم المبلغ على دفعات',
    'en': 'Split the amount into payments',
    'fr': 'Payez en plusieurs fois',
    'tr': 'Tutarı taksitlere bölün',
    'id': 'Bagi jumlah menjadi beberapa pembayaran',
    'ur': 'رقم قسطوں میں ادا کریں',
    'ms': 'Bahagikan jumlah kepada beberapa bayaran',
  },
  'noFee': {
    'ar': 'بدون رسوم إضافية',
    'en': 'No extra fee',
    'fr': 'Sans frais supplémentaires',
    'tr': 'Ek ücret yok',
    'id': 'Tanpa biaya tambahan',
    'ur': 'کوئی اضافی فیس نہیں',
    'ms': 'Tiada caj tambahan',
  },
  'fee': {
    'ar': 'يشمل رسوم :p%',
    'en': 'Includes a :p% fee',
    'fr': 'Frais de :p% inclus',
    'tr': '%:p ücret dahil',
    'id': 'Termasuk biaya :p%',
    'ur': ':p% فیس شامل ہے',
    'ms': 'Termasuk caj :p%',
  },
};
