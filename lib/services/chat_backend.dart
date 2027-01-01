// ticket-chat-20261219: customer app glue for the WhatsApp-style booking chat.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../widgets/chat_media.dart';
import '../widgets/whatsapp_chat.dart';
import '../widgets/order_actions.dart';
import 'api_client.dart';

ChatBackend customerChatBackend(ApiClient api, int bookingId) => ChatBackend(
      load: (after) async => ((await api.get('/bookings/$bookingId/chat', {'after': '$after'})) as Map).cast<String, dynamic>(),
      send: (fields, {bytes, fileName}) async {
        final r = bytes == null
            ? await api.post('/bookings/$bookingId/chat', fields)
            : await api.postMultipart('/bookings/$bookingId/chat', fields, files: [MapEntry('file::${fileName ?? 'voice.m4a'}', bytes)]);
        return ((r as Map)['message'] as Map).cast<String, dynamic>();
      },
      pay: (context) => payForBooking(context, bookingId), // the chat drops the button once the server has the money
    );

Route<void> bookingChatRoute(ApiClient api, int bookingId) => MaterialPageRoute(builder: (_) => WaChatScreen(backend: customerChatBackend(api, bookingId)));

Future<void> openBookingChat(BuildContext context, int bookingId) {
  final api = context.read<AppState>().api;
  return openChatOnce(Navigator.of(context), bookingId, (_) => WaChatScreen(backend: customerChatBackend(api, bookingId)));
}

Future<void> openChatList(BuildContext context, String title) {
  final api = context.read<AppState>().api;
  return Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => WaChatListScreen(
      title: title,
      emptyText: 'لا توجد محادثات بعد. بعد ما تحجز رحلة تقدر تراسل المكتب من هنا.',
      backend: ChatListBackend(load: () async => ((await api.get('/chats')) as Map).cast<String, dynamic>()),
      chatFor: (id) => customerChatBackend(api, id),
    ),
  ));
}

Future<int> fetchChatUnread(ApiClient api) async {
  try {
    final r = await api.get('/chats/unread');
    return ((r as Map)['unread_total'] as num?)?.toInt() ?? 0;
  } catch (_) {
    return 0;
  }
}

/// Chat state for one booking: whether its chat is still open (trip not ended, not cancelled — decided by
/// the server) and how many office messages are unread. Drives the floating WhatsApp button on tracking.
Future<({bool open, int unread})> fetchBookingChatState(ApiClient api, int bookingId) async {
  try {
    final r = (await api.get('/chats/unread')) as Map;
    final ids = ((r['open_booking_ids'] as List?) ?? const []).map((e) => (e as num).toInt());
    return (open: ids.contains(bookingId), unread: (r['unread_total'] as num?)?.toInt() ?? 0);
  } catch (_) {
    return (open: false, unread: 0);
  }
}

/// chat-fab-20261225: every booking whose chat is open now (soonest trip first) + unread messages. Throws offline.
Future<({List<int> open, int unread})> fetchChatSummary(ApiClient api) async {
  final r = (await api.get('/chats/unread')) as Map;
  return (
    open: ((r['open_booking_ids'] as List?) ?? const []).map((e) => (e as num).toInt()).toList(),
    unread: (r['unread_total'] as num?)?.toInt() ?? 0,
  );
}
