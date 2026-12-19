import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// booking-ticket-20261209 «تذكرة الحجز» — same payload and look as the site's
/// ticket (built server-side by `BookingTicket::payload`, inside /tracking as
/// `ticket`). Labels arrive translated; the barcode is drawn from the server's
/// Code 128 module string, so app and site show the identical barcode.
class BookingTicketCard extends StatelessWidget {
  final Map<String, dynamic> t;
  const BookingTicketCard({super.key, required this.t});

  static const _ink = Color(0xFF1E1A14);
  static const _gold = Color(0xFFD9B45A);
  static const _muted = Color(0xFF6B6253);
  static const _line = Color(0xFFE3D9C4);
  static const _bg = Color(0xFFF4EFE4);

  Map<String, dynamic> _m(String k) => (t[k] as Map?)?.cast<String, dynamic>() ?? const {};
  String _l(String k) => '${_m('labels')[k] ?? k}';
  String _s(dynamic v) => v == null ? '' : '$v';

  String _money(dynamic v, String cur) {
    final n = (v as num?)?.round() ?? 0;
    final s = n.abs().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
    return '${n < 0 ? '-' : ''}$s $cur';
  }

  @override
  Widget build(BuildContext context) {
    final status = _m('status');
    final pay = _m('payment');
    final trip = _m('trip');
    final room = _m('room');
    final company = _m('company');
    final applicant = _m('applicant');
    final cur = _s(pay['currency']);
    final changes = (t['changes'] as List?) ?? const [];
    final url = _s(t['url']);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final payKey = _s(pay['key']);
    final remaining = (pay['remaining'] as num?)?.toDouble() ?? 0;

    final (Color badgeBg, Color badgeFg) = switch (_s(status['tone'])) {
      'red' => (const Color(0xFFFDE2E1), const Color(0xFF9B1C1C)),
      'blue' => (const Color(0xFFDCE8FF), const Color(0xFF1D3F8A)),
      'gray' => (const Color(0xFFE7E2D8), const Color(0xFF3F3A30)),
      _ => (_gold, _ink),
    };
    final (Color payBg, Color payFg) = switch (payKey) {
      'paid' => (const Color(0xFFE6F6EC), const Color(0xFF145C34)),
      'awaiting' => (const Color(0xFFFFEDE0), const Color(0xFF8A3B0F)),
      _ => (const Color(0xFFFFF6E0), const Color(0xFF7A5A12)),
    };

    Widget cell(String label, String value, {bool ltr = false}) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 12, color: _muted)),
            const SizedBox(height: 2),
            Text(value,
                textDirection: ltr ? TextDirection.ltr : null,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _ink)),
          ],
        );

    final cells = <Widget>[
      cell(_l('persons'), _s(t['persons_text'])),
      cell(_l('room'), _s(room['text'])),
      if (t['makkah_text'] != null) cell(_l('makkah'), _s(t['makkah_text'])),
      if (t['madinah_text'] != null && ((t['madinah_days'] as num?) ?? 0) > 0) cell(_l('madinah'), _s(t['madinah_text'])),
      if (t['hotel'] != null) cell(_l('hotel'), _s(t['hotel'])),
      if (t['bus'] != null) cell(_l('bus'), _s(t['bus'])),
      cell(_l('applicant'), _s(applicant['name'])),
      cell(_l('phone'), _s(applicant['phone']).isEmpty ? '—' : _s(applicant['phone']), ltr: true),
    ];

    Widget sumRow(String k, String v, {Color? color, bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(child: Text(k, style: TextStyle(fontSize: 14, color: color ?? _ink))),
            Text(v, style: TextStyle(fontSize: 14, fontWeight: bold ? FontWeight.w800 : FontWeight.w700, color: color ?? _ink)),
          ]),
        );

    Widget iconBtn(IconData icon, String tip, Color c, VoidCallback onTap) => Tooltip(
          message: tip,
          child: Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: _line)),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: SizedBox(width: 44, height: 44, child: Icon(icon, size: 20, color: c, semanticLabel: tip)),
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(_l('title'), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: _ink))),
          if (url.isNotEmpty) ...[
            iconBtn(Icons.share_outlined, _l('share'), const Color(0xFF1E7B4B), () {
              SharePlus.instance.share(ShareParams(text: '${_l('title')} ${_s(t['ref'])}\n${_s(trip['title'])}\n$url'));
            }),
            const SizedBox(width: 8),
            iconBtn(Icons.print_outlined, _l('print'), _ink, () {
              launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
            }),
          ],
        ]),
        const SizedBox(height: 10),
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [BoxShadow(color: Color(0x1A3C2D0F), blurRadius: 24, offset: Offset(0, 6))],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              color: _ink,
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(rtl ? 'عمرة واي' : 'Omraway', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _gold)),
                      Text(
                        [_s(company['name']), _s(company['city'])].where((e) => e.isNotEmpty).join(' — '),
                        style: const TextStyle(fontSize: 12, color: Color(0xFFCFC6B4)),
                      ),
                    ]),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: badgeBg, borderRadius: BorderRadius.circular(999)),
                    child: Text(_s(status['label']), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: badgeFg)),
                  ),
                ]),
                const SizedBox(height: 12),
                Text(_s(trip['title']), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white, height: 1.4)),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_l('go'), style: const TextStyle(fontSize: 11, color: Color(0xFFCFC6B4))),
                      Text(_s(trip['departure_label']).isEmpty ? '—' : _s(trip['departure_label']),
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
                      Text([_s(trip['departure_times']), _s(trip['departure_city'])].where((e) => e.isNotEmpty).join(' · '),
                          style: const TextStyle(fontSize: 12, color: Color(0xFFCFC6B4))),
                    ]),
                  ),
                  Icon(rtl ? Icons.arrow_back : Icons.arrow_forward, color: _gold, size: 20),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(_l('return'), style: const TextStyle(fontSize: 11, color: Color(0xFFCFC6B4))),
                      Text(_s(trip['return_label']).isEmpty ? '—' : _s(trip['return_label']),
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
                      Text(_s(t['duration_text']), style: const TextStyle(fontSize: 12, color: Color(0xFFCFC6B4))),
                    ]),
                  ),
                ]),
              ]),
            ),
            Container(
              color: payBg,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              child: Row(children: [
                Expanded(child: Text(_s(pay['label']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: payFg))),
                if (remaining > 0) // ticket-chat-20261219: no price on the ticket, only what is still owed
                  Text(_money(pay['remaining'], cur),
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: payFg)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
              child: LayoutBuilder(builder: (context, c) {
                final w = (c.maxWidth - 12) / 2;
                return Wrap(
                  spacing: 12,
                  runSpacing: 14,
                  children: [for (final x in cells) SizedBox(width: w, child: x)],
                );
              }),
            ),
            if (_s(trip['departure_location']).isNotEmpty)
              Padding(padding: const EdgeInsets.fromLTRB(18, 0, 18, 14), child: cell(_l('departure_point'), _s(trip['departure_location']))),
            if (remaining > 0)
              Container(
                margin: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFF7F3EA), borderRadius: BorderRadius.circular(12)),
                child: sumRow('${_l('remaining')}${pay['remaining_note'] != null ? ' — ${pay['remaining_note']}' : ''}', _money(remaining, cur),
                    color: const Color(0xFF7A5A12), bold: true),
              ),
            SizedBox(
              height: 24,
              child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: CustomPaint(size: const Size(double.infinity, 2), painter: _DashPainter()),
                ),
                const Positioned(left: -12, child: CircleAvatar(radius: 12, backgroundColor: _bg)),
                const Positioned(right: -12, child: CircleAvatar(radius: 12, backgroundColor: _bg)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
              child: Column(children: [
                // ticket-chat-20261219: QR (the office scans it at the bus); old payloads keep the barcode
                if (_s((t['qr'] as Map?)?['text']).isNotEmpty)
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE9E1D2))),
                    child: QrImageView(
                      data: _s((t['qr'] as Map?)?['text']),
                      size: 176,
                      padding: EdgeInsets.zero,
                      semanticsLabel: _s(t['ref']),
                      eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: _ink),
                      dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: _ink),
                    ),
                  )
                else
                  Semantics(
                    label: _s(t['ref']),
                    child: CustomPaint(
                      size: Size(double.infinity, 64),
                      painter: _BarcodePainter(_s((t['barcode'] as Map?)?['modules'])),
                    ),
                  ),
                const SizedBox(height: 8),
                Text(_s(t['ref']),
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 3, color: _ink)),
                const SizedBox(height: 4),
                if (_s(t['boarded_at']).isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(color: const Color(0xFFE7F6EC), borderRadius: BorderRadius.circular(99)),
                    child: const Text('✓ تم الركوب', style: TextStyle(color: Color(0xFF16733A), fontWeight: FontWeight.w700, fontSize: 12)),
                  ),
                ],
                const SizedBox(height: 4),
                Text(_l('barcode_hint').replaceAll('الباركود', 'رمز QR').replaceAll('barcode', 'QR code').replaceAll('Barcode', 'QR code'),
                    textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: _muted)),
              ]),
            ),
          ]),
        ),
        if (changes.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: _line)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text(_l('changes_title'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _ink))),
                Text(_l('last_update').replaceAll(':t', _s((changes.first as Map)['time_ago'])),
                    style: const TextStyle(fontSize: 12, color: _muted)),
              ]),
              for (var i = 0; i < changes.length; i++) ...[
                const SizedBox(height: 10),
                _changeBlock((changes[i] as Map).cast<String, dynamic>(), rtl),
                if (i < changes.length - 1) const Padding(padding: EdgeInsets.only(top: 10), child: Divider(height: 1, color: Color(0xFFF0EADC))),
              ],
            ]),
          ),
        ],
      ]),
    );
  }

  Widget _changeBlock(Map<String, dynamic> c, bool rtl) {
    final items = (c['items'] as List?) ?? const [];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${_s(c['by']).isEmpty ? _l('office') : _s(c['by'])} · ${_s(c['time_ago'])}',
          style: const TextStyle(fontSize: 13, color: _muted)),
      for (final it in items)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text.rich(TextSpan(style: const TextStyle(fontSize: 14, color: _ink), children: [
            TextSpan(text: '${_s((it as Map)['label'])}: '),
            TextSpan(text: _s(it['old']), style: const TextStyle(color: Color(0xFF9A8F7C), decoration: TextDecoration.lineThrough)),
            TextSpan(text: rtl ? ' ← ' : ' → '),
            TextSpan(text: _s(it['new']), style: const TextStyle(fontWeight: FontWeight.w800)),
          ])),
        ),
      if (_s(c['note']).isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('«${_s(c['note'])}»', style: const TextStyle(fontSize: 13, color: Color(0xFF4A4335))),
        ),
    ]);
  }
}

class _DashPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFFE3D9C4)
      ..strokeWidth = 2;
    for (double x = 0; x < size.width; x += 10) {
      canvas.drawLine(Offset(x, 0), Offset(x + 5, 0), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Code 128 from the server's module widths (bar, space, bar, …), centred and
/// scaled to whole pixels so the bars stay crisp and scannable.
class _BarcodePainter extends CustomPainter {
  final String modules;
  _BarcodePainter(this.modules);

  @override
  void paint(Canvas canvas, Size size) {
    if (modules.isEmpty) return;
    final widths = modules.split('').map((e) => int.tryParse(e) ?? 1).toList();
    final total = widths.fold<int>(0, (a, b) => a + b) + 20; // + quiet zones
    final unit = (size.width / total).floorToDouble().clamp(1.0, 3.0);
    var x = (size.width - unit * (total - 20)) / 2;
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final ink = Paint()..color = const Color(0xFF1E1A14);
    for (var i = 0; i < widths.length; i++) {
      final w = widths[i] * unit;
      if (i.isEven) canvas.drawRect(Rect.fromLTWH(x, 0, w, size.height), ink);
      x += w;
    }
  }

  @override
  bool shouldRepaint(covariant _BarcodePainter old) => old.modules != modules;
}
