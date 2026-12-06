import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'image_viewer_page.dart';
import 'media_cache.dart';
import 'room_media_page.dart';
import 'video_player_page.dart';

/// The image viewer and video player for a room's photos and videos, with
/// swiping (or the arrow buttons / keys on desktop) to the next or previous
/// one. Opened from [RoomMediaPage]; newer items are to the left, as in the
/// grid. Pages back through older history as the user nears the end.
class MediaPagerPage extends StatefulWidget {
  final RoomMediaLoader loader;
  final int initialIndex;

  const MediaPagerPage({
    required this.loader,
    required this.initialIndex,
    super.key,
  });

  static Future<void> open(
    BuildContext context,
    RoomMediaLoader loader,
    Event event,
  ) {
    final index = loader.items(RoomMediaKind.visual).indexOf(event);
    return Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 150),
        reverseTransitionDuration: const Duration(milliseconds: 120),
        pageBuilder: (_, _, _) =>
            MediaPagerPage(loader: loader, initialIndex: index < 0 ? 0 : index),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  State<MediaPagerPage> createState() => _MediaPagerPageState();
}

class _MediaPagerPageState extends State<MediaPagerPage> {
  late final PageController _pages = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;
  bool _zoomed = false;
  final _focus = <String, FocusNode>{};

  FocusNode _focusFor(Event e) => _focus.putIfAbsent(e.eventId, FocusNode.new);

  RoomMediaLoader get loader => widget.loader;
  List<Event> get _items => loader.items(RoomMediaKind.visual);

  @override
  void initState() {
    super.initState();
    loader.addListener(_changed);
    _onPage(_index);
  }

  @override
  void dispose() {
    loader.removeListener(_changed);
    _pages.dispose();
    for (final f in _focus.values) {
      f.dispose();
    }
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _onPage(int i) {
    setState(() {
      _index = i;
      _zoomed = false;
    });
    // The page that was focused may be gone; give the keys to this one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && i < _items.length) _focusFor(_items[i]).requestFocus();
    });
    // Older items are loaded a batch ahead of the user.
    if (i >= _items.length - 3) loader.ensure(RoomMediaKind.visual, i + 30);
    // Fetch the neighbouring images so a swipe shows them straight away.
    for (final n in [i - 1, i + 1]) {
      if (n < 0 || n >= _items.length) continue;
      final e = _items[n];
      if (e.messageType == MessageTypes.Image) {
        unawaited(MediaCache.load(e).then((_) {}, onError: (_) {}));
      }
    }
  }

  void _go(int delta) {
    final target = _index + delta;
    if (target < 0 || target >= _items.length) return;
    _pages.animateToPage(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  bool get _touchFirst =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final hasPrev = _index > 0;
    final hasNext = _index < items.length - 1;
    return CallbackShortcuts(
      // The video player handles the arrow keys itself (seeking), so these
      // only fire on images.
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(1),
        const SingleActivator(LogicalKeyboardKey.pageUp): () => _go(-1),
        const SingleActivator(LogicalKeyboardKey.pageDown): () => _go(1),
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            ScrollConfiguration(
              // Let a mouse drag swipe too, like a finger.
              behavior: ScrollConfiguration.of(context)
                  .copyWith(dragDevices: PointerDeviceKind.values.toSet()),
              child: PageView.builder(
                controller: _pages,
                physics: _zoomed
                    ? const NeverScrollableScrollPhysics()
                    : const PageScrollPhysics(),
                itemCount: items.length,
                onPageChanged: _onPage,
                itemBuilder: (context, i) {
                  final e = items[i];
                  return e.messageType == MessageTypes.Video
                      ? VideoPlayerPage(
                          key: ValueKey(e.eventId),
                          event: e,
                          focusNode: _focusFor(e),
                        )
                      : ImageViewerPage(
                          key: ValueKey(e.eventId),
                          event: e,
                          focusNode: _focusFor(e),
                          onZoomChanged: (z) {
                            if (i == _index && mounted) {
                              setState(() => _zoomed = z);
                            }
                          },
                        );
                },
              ),
            ),
            if (!_touchFirst && hasPrev)
              Positioned(
                left: 8,
                top: 0,
                bottom: 0,
                child: Center(
                  child: _ArrowButton(
                    tooltip: 'Newer',
                    icon: Icons.chevron_left_rounded,
                    onPressed: () => _go(-1),
                  ),
                ),
              ),
            if (!_touchFirst && hasNext)
              Positioned(
                right: 8,
                top: 0,
                bottom: 0,
                child: Center(
                  child: _ArrowButton(
                    tooltip: 'Older',
                    icon: Icons.chevron_right_rounded,
                    onPressed: () => _go(1),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ArrowButton extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  const _ArrowButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    style: IconButton.styleFrom(
      backgroundColor: const Color(0x66000000),
      foregroundColor: Colors.white,
    ),
    iconSize: 32,
    onPressed: onPressed,
    icon: Icon(icon),
  );
}
