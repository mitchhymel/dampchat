import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../widgets/motion.dart';
import '../widgets/swipe_to_dismiss.dart';
import 'image_viewer_page.dart';
import 'media_cache.dart';
import 'room_media_page.dart';
import 'video_player_page.dart';

/// The image viewer and video player for a room's photos and videos, with
/// swiping (or the arrow buttons / keys on desktop) to the next or previous
/// one. Opened from the Media grid, which has the newest first, or from a
/// picture or video in the chat, where older items are to the left and newer
/// ones to the right ([oldestLeft]). Pages through more of the history as the
/// user nears either end. On phones, dragging up or down closes it.
class MediaPagerPage extends StatefulWidget {
  final RoomMediaLoader loader;
  final int initialIndex;

  const MediaPagerPage({
    required this.loader,
    required this.initialIndex,
    this.ownsLoader = false,
    this.lookAhead = 30,
    this.oldestLeft = false,
    this.heroTag,
    this.placeholder,
    super.key,
  });

  /// Whether the page made [loader] for itself and disposes of it.
  final bool ownsLoader;

  /// How many more items to look for when the user nears the end.
  final int lookAhead;

  /// Whether items run left to right in the order they were sent, rather
  /// than newest first.
  final bool oldestLeft;

  /// The [Hero] tag of the picture in the chat the viewer was opened from,
  /// and the bytes it shows; see [ImageViewerPage].
  final Object? heroTag;
  final Uint8List? placeholder;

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

  /// Opens [event], a picture or video in the chat, and lets the user swipe to the
  /// photos and videos sent before and after it.
  static Future<void> openFromChat(
    BuildContext context,
    Event event, {
    Object? heroTag,
    Uint8List? placeholder,
  }) {
    final reduced = Motion.reduced(context);
    final hero = !reduced && heroTag != null;
    final loader = RoomMediaLoader.around(event);
    return Navigator.of(context).push(
      // Opaque, so the chat underneath (which may hold <video> platform
      // views on web) stops painting once the viewer is up.
      PageRouteBuilder(
        transitionDuration: reduced
            ? Duration.zero
            : hero
            ? Motion.hero
            : const Duration(milliseconds: 150),
        reverseTransitionDuration: reduced
            ? Duration.zero
            : hero
            ? const Duration(milliseconds: 200)
            : const Duration(milliseconds: 120),
        pageBuilder: (_, _, _) => MediaPagerPage(
          loader: loader,
          initialIndex: 0,
          ownsLoader: true,
          // An encrypted room is searched message by message, so don't go
          // further than a few swipes need.
          lookAhead: 3,
          oldestLeft: true,
          heroTag: hero ? heroTag : null,
          placeholder: placeholder,
        ),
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
  bool _dragging = false;
  final _focus = <String, FocusNode>{};

  FocusNode _focusFor(Event e) => _focus.putIfAbsent(e.eventId, FocusNode.new);

  RoomMediaLoader get loader => widget.loader;

  /// The items on show: the loader's, except that newer ones, which go in
  /// front and move every page along, wait until no swipe is under way.
  late List<Event> _items = List.of(loader.items(RoomMediaKind.visual));

  /// The item the viewer was opened on.
  String? _initialId;

  @override
  void initState() {
    super.initState();
    loader.addListener(_changed);
    _initialId = _items.elementAtOrNull(_index)?.eventId;
    _preload();
    // After the frame, since loading tells other listeners to rebuild.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focusCurrent();
      _loadMore();
    });
  }

  @override
  void dispose() {
    loader.removeListener(_changed);
    if (widget.ownsLoader) loader.dispose();
    _pages.dispose();
    for (final f in _focus.values) {
      f.dispose();
    }
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    _sync();
    _loadMore();
  }

  /// Takes over what the loader found since the last time.
  void _sync() {
    final latest = loader.items(RoomMediaKind.visual);
    if (latest.length == _items.length) return;
    final first = _items.firstOrNull;
    final added = first == null ? 0 : latest.indexOf(first);
    if (added > 0) {
      final position = _pages.hasClients ? _pages.position : null;
      // Before the first layout, or mid-swipe: again when that's over.
      if (position == null || !position.hasPixels) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _sync();
        });
        return;
      }
      if (position.isScrollingNotifier.value) return;
      // Every page moves along by [added], so move the view with them.
      position.correctBy(added * position.viewportDimension);
      _index += added;
    }
    setState(() => _items = List.of(latest));
    _preload();
  }

  /// Looks for more items ahead of the user, in both directions.
  void _loadMore() {
    final all = loader.items(RoomMediaKind.visual);
    if (_index >= _items.length) return;
    final at = all.indexOf(_items[_index]);
    if (at >= all.length - 3 &&
        !loader.done &&
        !loader.loading &&
        loader.error == null) {
      unawaited(loader.ensure(RoomMediaKind.visual, at + 1 + widget.lookAhead));
    }
    if (at < 3 &&
        !loader.newerDone &&
        !loader.loadingNewer &&
        loader.newerError == null) {
      unawaited(loader.ensureNewer(RoomMediaKind.visual, widget.lookAhead));
    }
  }

  /// Fetches the neighbouring images so a swipe shows them straight away.
  void _preload() {
    for (final n in [_index - 1, _index + 1]) {
      if (n < 0 || n >= _items.length) continue;
      final e = _items[n];
      if (e.messageType == MessageTypes.Image) {
        unawaited(MediaCache.load(e).then((_) {}, onError: (_) {}));
      }
    }
  }

  void _focusCurrent() {
    if (_index < _items.length) _focusFor(_items[_index]).requestFocus();
  }

  void _onPage(int i) {
    // The view moved along with its page when newer items came in.
    if (i == _index) return;
    setState(() {
      _index = i;
      _zoomed = false;
    });
    // The page that was focused may be gone; give the keys to this one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusCurrent();
    });
    // A swipe also gives a failed search another go.
    loader.clearErrors();
    _loadMore();
    _preload();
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

  /// Shows the page to the left (-1) or right (1) of this one.
  void _goSide(int side) => _go(widget.oldestLeft ? -side : side);

  bool get _touchFirst =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final hasNewer = _index > 0;
    final hasOlder = _index < items.length - 1;
    final oldestLeft = widget.oldestLeft;
    final hasLeft = oldestLeft ? hasOlder : hasNewer;
    final hasRight = oldestLeft ? hasNewer : hasOlder;
    return CallbackShortcuts(
      // The video player handles the arrow keys itself (seeking), so these
      // only fire on images.
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _goSide(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _goSide(1),
        const SingleActivator(LogicalKeyboardKey.pageUp): () => _goSide(-1),
        const SingleActivator(LogicalKeyboardKey.pageDown): () => _goSide(1),
      },
      child: SwipeToDismiss(
        enabled: SwipeToDismiss.supported && !_zoomed,
        onDragging: (dragging) => setState(() => _dragging = dragging),
        child: Scaffold(
          // SwipeToDismiss paints the black, so it can fade it.
          backgroundColor: Colors.transparent,
          body: Stack(
            fit: StackFit.expand,
            children: [
              ScrollConfiguration(
                // Let a mouse drag swipe too, like a finger.
                behavior: ScrollConfiguration.of(context)
                    .copyWith(dragDevices: PointerDeviceKind.values.toSet()),
                child: NotificationListener<ScrollEndNotification>(
                  onNotification: (_) {
                    // Newer items that came in during the swipe.
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _sync();
                    });
                    return false;
                  },
                  child: PageView.builder(
                    controller: _pages,
                    // The list is newest first; this puts older to the left.
                    reverse: oldestLeft,
                    physics: _zoomed
                        ? const NeverScrollableScrollPhysics()
                        : const PageScrollPhysics(),
                    itemCount: items.length,
                    onPageChanged: _onPage,
                    // Pages keep their state when newer items move them along.
                    findChildIndexCallback: (key) {
                      final id = (key as ValueKey<String>).value;
                      final i = items.indexWhere((e) => e.eventId == id);
                      return i < 0 ? null : i;
                    },
                    itemBuilder: (context, i) => _page(items[i]),
                  ),
                ),
              ),
              if (!_touchFirst && hasLeft)
                Positioned(
                  left: 8,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: _ArrowButton(
                      tooltip: oldestLeft ? 'Older' : 'Newer',
                      icon: Icons.chevron_left_rounded,
                      onPressed: () => _goSide(-1),
                    ),
                  ),
                ),
              if (!_touchFirst && hasRight)
                Positioned(
                  right: 8,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: _ArrowButton(
                      tooltip: oldestLeft ? 'Newer' : 'Older',
                      icon: Icons.chevron_right_rounded,
                      onPressed: () => _goSide(1),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _page(Event e) {
    final key = ValueKey(e.eventId);
    if (e.messageType == MessageTypes.Video) {
      return VideoPlayerPage(
        key: key,
        event: e,
        focusNode: _focusFor(e),
        background: Colors.transparent,
        showChrome: !_dragging,
      );
    }
    final initial = e.eventId == _initialId;
    return ImageViewerPage(
      key: key,
      event: e,
      focusNode: _focusFor(e),
      heroTag: initial ? widget.heroTag : null,
      placeholder: initial ? widget.placeholder : null,
      background: Colors.transparent,
      showChrome: !_dragging,
      onZoomChanged: (zoomed) {
        if (mounted && e.eventId == _items[_index].eventId) {
          setState(() => _zoomed = zoomed);
        }
      },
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
