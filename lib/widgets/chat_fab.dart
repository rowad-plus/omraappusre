import 'dart:async';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:provider/provider.dart';

import '../l10n/translations.dart';
import '../services/chat_backend.dart';
import '../state/app_state.dart';

/// chat-fab-20261225: the green WhatsApp-style button over the bottom bar on every tab. Shown from the
/// moment of booking until the trip ends (the server decides which chats are open), then it goes away.
class ChatFab extends StatefulWidget {
  /// Changing it (the tab) refreshes the button.
  final int tab;
  const ChatFab({super.key, required this.tab});

  @override
  State<ChatFab> createState() => _ChatFabState();
}

class _ChatFabState extends State<ChatFab> with WidgetsBindingObserver {
  AppState? _app;
  bool _loggedIn = false;
  bool _busy = false;
  List<int> _open = const [];
  int _unread = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _app = context.read<AppState>()..addListener(_onApp);
    _onApp();
    AppState.booked.addListener(_load);
    _timer = Timer.periodic(const Duration(seconds: 60), (_) {
      final s = WidgetsBinding.instance.lifecycleState;
      if (s == null || s == AppLifecycleState.resumed) _load();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    AppState.booked.removeListener(_load);
    _app?.removeListener(_onApp);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didUpdateWidget(ChatFab old) {
    super.didUpdateWidget(old);
    if (old.tab != widget.tab) _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  void _onApp() {
    final now = _app?.isLoggedIn == true;
    if (now == _loggedIn) return;
    _loggedIn = now;
    if (now) {
      _load();
    } else if (mounted) {
      setState(() { _open = const []; _unread = 0; });
    }
  }

  Future<void> _load() async {
    if (!_loggedIn || _busy) return;
    _busy = true;
    final r = await fetchChatSummary(_app!.api).catchError((_) => (open: _open, unread: _unread));
    _busy = false;
    if (!mounted || !_loggedIn) return;
    setState(() { _open = r.open; _unread = r.unread; });
  }

  Future<void> _tap() async {
    // one trip ahead: straight into its conversation, otherwise the list
    if (_open.length == 1) {
      await openBookingChat(context, _open.first);
    } else {
      await openChatList(context, tr('more_menu.chats'));
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loggedIn || _open.isEmpty) return const SizedBox.shrink();
    return Stack(clipBehavior: Clip.none, children: [
      FloatingActionButton(
        heroTag: 'chat-fab-shell',
        backgroundColor: const Color(0xFF25D366),
        foregroundColor: Colors.white,
        shape: const CircleBorder(),
        tooltip: tr('more_menu.chats'),
        onPressed: _tap,
        child: const FaIcon(FontAwesomeIcons.whatsapp, size: 30),
      ),
      if (_unread > 0)
        Positioned(
          top: -4,
          right: -4,
          child: IgnorePointer(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              constraints: const BoxConstraints(minWidth: 22),
              decoration: BoxDecoration(color: Colors.red, borderRadius: BorderRadius.circular(11), border: Border.all(color: Colors.white, width: 2)),
              child: Text(_unread > 99 ? '99+' : '$_unread',
                  textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
            ),
          ),
        ),
    ]);
  }
}
