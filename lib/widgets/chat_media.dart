// chat-links-20270101: what the booking chats of the three apps share (customer, offices, customer service; same file in
// each): links that open, a real map for a place, a card for a link, and one open screen per conversation.
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

final Map<int, Route<void>> _openChats = {};

/// Opens a conversation. If it is already open (a notification of the same booking), goes back to it instead of a copy.
Future<void> openChatOnce(NavigatorState nav, int bookingId, WidgetBuilder builder) async {
  final old = _openChats[bookingId];
  if (old != null && old.isActive && identical(old.navigator, nav)) {
    nav.popUntil((r) => identical(r, old));
    return;
  }
  final route = MaterialPageRoute<void>(builder: builder);
  _openChats[bookingId] = route;
  try {
    await nav.push(route);
  } finally {
    if (identical(_openChats[bookingId], route)) _openChats.remove(bookingId);
  }
}

Future<void> openChatLink(BuildContext context, String url) async {
  final m = ScaffoldMessenger.maybeOf(context);
  final u = Uri.tryParse(url);
  var ok = false;
  if (u != null && const ['http', 'https'].contains(u.scheme)) {
    try {
      ok = await launchUrl(u, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
  if (!ok) m?.showSnackBar(const SnackBar(content: Text('تعذّر فتح الرابط.')));
}

void openChatPlace(BuildContext context, double lat, double lng) =>
    openChatLink(context, 'https://www.google.com/maps/search/?api=1&query=$lat,$lng');

final _re = RegExp(r'''((?:https?://|www\.)[^\s<>"'،؛]+)''', caseSensitive: false);

/// The text cut into plain parts (url null) and parts that open something.
List<({String text, String? url})> chatParts(String s) {
  final out = <({String text, String? url})>[];
  var at = 0;
  for (final m in _re.allMatches(s)) {
    var t = m[0]!;
    t = t.replaceFirst(RegExp(r'[.,;:!?)\]}»]+$'), '');
    if (m.start > at) out.add((text: s.substring(at, m.start), url: null));
    final l = t.toLowerCase();
    out.add((text: t, url: l.startsWith('http') ? t : 'https://$t'));
    at = m.start + t.length;
  }
  if (at < s.length) out.add((text: s.substring(at), url: null));
  return out;
}

/// Message text whose links open on a tap. Phone numbers stay plain text (owner, 2027-01-02).
class ChatText extends StatefulWidget {
  final String text;
  final TextStyle style;
  final Color linkColor;
  const ChatText(this.text, {super.key, required this.style, this.linkColor = const Color(0xFF027EB5)});
  @override
  State<ChatText> createState() => _ChatTextState();
}

class _ChatTextState extends State<ChatText> {
  final _taps = <TapGestureRecognizer>[];
  late List<InlineSpan> _spans = _make();

  List<InlineSpan> _make() {
    for (final t in _taps) {
      t.dispose();
    }
    _taps.clear();
    return [
      for (final p in chatParts(widget.text))
        if (p.url == null)
          TextSpan(text: p.text)
        else
          TextSpan(
            text: p.text,
            style: TextStyle(color: widget.linkColor, decoration: TextDecoration.underline, decorationColor: widget.linkColor),
            recognizer: (() {
              final t = TapGestureRecognizer()..onTap = () => openChatLink(context, p.url!);
              _taps.add(t);
              return t;
            })(),
          ),
    ];
  }

  @override
  void didUpdateWidget(ChatText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text || old.linkColor != widget.linkColor) _spans = _make();
  }

  @override
  void dispose() {
    for (final t in _taps) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text.rich(TextSpan(children: _spans), style: widget.style);
}

/// Title and picture of the first link in a message, prepared by the server ({url, host, title, desc, image, map}).
class ChatLinkCard extends StatelessWidget {
  final Map link;
  final double width;
  const ChatLinkCard(this.link, {super.key, this.width = 250});

  /// A card is worth showing only when the server could read the page.
  static bool has(dynamic l) => l is Map && '${l['title'] ?? ''}'.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final image = '${link['image'] ?? ''}', desc = '${link['desc'] ?? ''}';
    return InkWell(
      onTap: () => openChatLink(context, '${link['url']}'),
      child: Container(
        width: width,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: const Color(0xFFF4F5F6), borderRadius: BorderRadius.circular(8)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (image.startsWith('https://'))
            Image.network(image, width: width, height: 120, fit: BoxFit.cover, errorBuilder: (a, b, c) => const SizedBox.shrink()),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${link['title']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, height: 1.4, fontWeight: FontWeight.w700, color: Color(0xFF111B21))),
              if (desc.isNotEmpty) Text(desc, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, height: 1.4, color: Color(0xFF54656F))),
              Text('${link['host']}', textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 12, color: Color(0xFF54656F))),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// A real map (OpenStreetMap) around one point; a tap opens the maps app.
class ChatMap extends StatelessWidget {
  final double lat, lng, height;
  final double? width;
  final String? label;
  final bool tap;
  const ChatMap({super.key, required this.lat, required this.lng, this.height = 140, this.width, this.label, this.tap = true});

  static const _z = 15, _t = 256.0;

  /// Where a point falls on the world map at this zoom, in tiles.
  static (double, double) tileOf(double lat, double lng) {
    final n = math.pow(2, _z).toDouble(), r = lat.clamp(-85.0, 85.0) * math.pi / 180;
    return ((lng + 180) / 360 * n, (1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * n);
  }

  @override
  Widget build(BuildContext context) {
    final (cx, cy) = tileOf(lat, lng);
    final map = SizedBox(
      height: height,
      width: width ?? double.infinity,
      child: LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth, x0 = cx * _t - w / 2, y0 = cy * _t - height / 2, max = 1 << _z;
        return ClipRect(
          child: Stack(children: [
            Positioned.fill(child: Container(color: const Color(0xFFE9E5DC))),
            for (var x = (x0 / _t).floor(); x * _t < x0 + w; x++)
              for (var y = (y0 / _t).floor(); y * _t < y0 + height; y++)
                if (y >= 0 && y < max)
                  Positioned(
                    left: x * _t - x0,
                    top: y * _t - y0,
                    width: _t,
                    height: _t,
                    child: Image.network('https://tile.openstreetmap.org/$_z/${x % max}/$y.png',
                        headers: const {'User-Agent': 'Omraway app (https://omraway.com)'}, gaplessPlayback: true, errorBuilder: (a, b, c) => const SizedBox.shrink()),
                  ),
            Positioned(left: w / 2 - 20, top: height / 2 - 38, child: const Icon(Icons.location_on, color: Color(0xFFD32F2F), size: 40)),
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                  color: Colors.white.withValues(alpha: .8),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: const Text('© OpenStreetMap', textDirection: TextDirection.ltr, style: TextStyle(fontSize: 9, color: Color(0xFF54656F)))),
            ),
          ]),
        );
      }),
    );
    final name = (label ?? '').trim();
    return Semantics(
      button: tap,
      label: name.isEmpty ? 'موقع على الخريطة' : 'موقع: $name',
      child: GestureDetector(
        onTap: tap ? () => openChatPlace(context, lat, lng) : null,
        child: SizedBox(
          width: width,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(borderRadius: BorderRadius.circular(8), child: map),
            if (tap || name.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (name.isNotEmpty) Text(name, style: const TextStyle(fontSize: 14, height: 1.4, fontWeight: FontWeight.w600, color: Color(0xFF111B21))),
                  if (tap) const Text('افتح في الخرائط', style: TextStyle(fontSize: 13.5, height: 1.5, fontWeight: FontWeight.w700, color: Color(0xFF027EB5))),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}
