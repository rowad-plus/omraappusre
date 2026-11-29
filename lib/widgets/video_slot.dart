/// 2026-11-30: phones only have a few hardware video decoders. When every trip
/// card and every video on the trip page opened its own player at once, some
/// players failed (crossed-out camera) and photo decoding starved too. Only
/// ONE video player may be alive in the whole app: claiming the slot releases
/// whoever held it before (that player disposes itself and shows its poster).
class VideoSlot {
  static Object? _owner;
  static void Function()? _release;

  static void claim(Object owner, void Function() release) {
    if (identical(_owner, owner)) return;
    final prev = _release;
    _owner = owner;
    _release = release;
    prev?.call();
  }

  static void free(Object owner) {
    if (identical(_owner, owner)) {
      _owner = null;
      _release = null;
    }
  }
}
