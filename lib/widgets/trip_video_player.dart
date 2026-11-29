import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../core/theme/app_colors.dart';
import 'video_slot.dart';

/// Company-uploaded trip video: tap to play / pause, 16:9 until the real
/// aspect ratio is known.
///
/// 2026-11-30: the player is created only when the user taps play (or right
/// away with [autoPlay]) and holds the app's single [VideoSlot] — opening a
/// trip with 3 videos used to start 3 players at once next to the card
/// videos, and phones ran out of decoders (videos failed, photos stalled).
class TripVideoPlayer extends StatefulWidget {
  final String url;
  final bool autoPlay;
  const TripVideoPlayer({super.key, required this.url, this.autoPlay = false});

  @override
  State<TripVideoPlayer> createState() => _TripVideoPlayerState();
}

class _TripVideoPlayerState extends State<TripVideoPlayer> {
  VideoPlayerController? _c;
  bool _ready = false;
  bool _failed = false;
  double? _ratio;

  @override
  void initState() {
    super.initState();
    if (widget.autoPlay) _start();
  }

  void _start() {
    if (_c != null) return;
    VideoSlot.claim(this, _release);
    final c = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    _c = c;
    setState(() {
      _failed = false;
      _ready = false;
    });
    c.addListener(_tick);
    c.initialize().then((_) {
      if (!mounted || _c != c) return;
      _ratio = c.value.aspectRatio > 0 ? c.value.aspectRatio : null;
      setState(() => _ready = true);
      c.play();
    }).catchError((_) {
      if (!mounted || _c != c) return;
      _release();
      setState(() => _failed = true);
    });
  }

  void _tick() {
    if (mounted) setState(() {});
  }

  /// Another video took the slot (or this one failed): drop the player and
  /// go back to the play tile. Tapping again restarts it.
  void _release() {
    final c = _c;
    if (c == null) return;
    _c = null;
    VideoSlot.free(this);
    c.removeListener(_tick);
    c.dispose();
    if (mounted) setState(() => _ready = false);
  }

  @override
  void dispose() {
    final c = _c;
    _c = null;
    VideoSlot.free(this);
    c?.removeListener(_tick);
    c?.dispose();
    super.dispose();
  }

  Widget _playCircle() => Container(
        width: 58,
        height: 58,
        decoration:
            const BoxDecoration(color: Colors.black45, shape: BoxShape.circle),
        child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 40),
      );

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final ratio = _ratio ?? 16 / 9;
    Widget body;
    if (c == null) {
      // Idle (or failed): a play tile; tap starts / retries.
      body = GestureDetector(
        onTap: _start,
        child: Center(
          child: _failed
              ? const Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.refresh_rounded, color: Colors.white70, size: 38),
                ])
              : _playCircle(),
        ),
      );
    } else if (!_ready) {
      body = const Center(
          child: SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: AppColors.brand)));
    } else {
      body = GestureDetector(
        onTap: () => c.value.isPlaying ? c.pause() : c.play(),
        child: Stack(alignment: Alignment.center, children: [
          VideoPlayer(c),
          if (!c.value.isPlaying) _playCircle(),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: VideoProgressIndicator(c,
                allowScrubbing: true,
                colors: const VideoProgressColors(playedColor: AppColors.brand)),
          ),
        ]),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: AspectRatio(
        aspectRatio: ratio,
        child: Container(color: Colors.black, child: body),
      ),
    );
  }
}
