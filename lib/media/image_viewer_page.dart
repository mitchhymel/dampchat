import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'copy_image.dart';
import 'media_cache.dart';
import 'media_info.dart';
import 'media_top_bar.dart';
import 'save_attachment.dart';
import '../theme/text_zoom.dart';
import '../widgets/motion.dart';

const _minScale = 1.0;
const _maxScale = 8.0;
const _doubleTapScale = 2.5;

/// Full-screen image viewer. Pinch, scroll-wheel or double-tap to zoom,
/// drag to pan. Shows the thumbnail straight away and swaps in the full
/// image once it's downloaded and decrypted.
class ImageViewerPage extends StatefulWidget {
  final Event event;

  /// Told when the image is zoomed in or back out, so a pager around the
  /// viewer can stop swiping while the user pans a zoomed image.
  final ValueChanged<bool>? onZoomChanged;

  /// Focus for the viewer's keyboard shortcuts, so a pager can move focus
  /// to the page it shows.
  final FocusNode? focusNode;

  /// The [Hero] tag of the picture in the chat the viewer was opened
  /// from: the image grows out of it and shrinks back into it.
  final Object? heroTag;

  /// The picture as the chat shows it (usually the thumbnail), shown at
  /// once while the full image loads and during the [Hero] flight.
  final Uint8List? placeholder;

  const ImageViewerPage({
    required this.event,
    this.onZoomChanged,
    this.focusNode,
    this.heroTag,
    this.placeholder,
    super.key,
  });

  static Future<void> open(
    BuildContext context,
    Event event, {
    Object? heroTag,
    Uint8List? placeholder,
  }) {
    final reduced = Motion.reduced(context);
    final hero = !reduced && heroTag != null;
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
        pageBuilder: (_, _, _) => ImageViewerPage(
          event: event,
          heroTag: hero ? heroTag : null,
          placeholder: placeholder,
        ),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  State<ImageViewerPage> createState() => _ImageViewerPageState();
}

class _ImageViewerPageState extends State<ImageViewerPage>
    with SingleTickerProviderStateMixin {
  final _transform = TransformationController();
  late final AnimationController _zoomAnim;
  Animation<Matrix4>? _zoomTween;
  Offset _lastTapDown = Offset.zero;
  Future<MatrixFile>? _thumb;
  late Future<MatrixFile> _full;
  bool _chromeVisible = true;
  bool _saving = false;
  bool _copying = false;

  Event get event => widget.event;

  @override
  void initState() {
    super.initState();
    // Ctrl+wheel and pinches zoom the image here, not the app's text.
    TextZoom.suppress.value++;
    _zoomAnim =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 200),
        )..addListener(() {
          final t = _zoomTween;
          if (t != null) _transform.value = t.value;
        });
    _transform.addListener(_onTransform);
    if (event.hasThumbnail && !event.isGif) {
      _thumb = MediaCache.loadImage(event, thumbnail: true);
    }
    _full = MediaCache.loadImage(event);
  }

  @override
  void dispose() {
    TextZoom.suppress.value--;
    _transform.removeListener(_onTransform);
    _transform.dispose();
    _zoomAnim.dispose();
    super.dispose();
  }

  double get _scale => _transform.value.getMaxScaleOnAxis();

  bool _zoomed = false;

  void _onTransform() {
    final zoomed = _scale > _minScale + 0.01;
    if (zoomed != _zoomed) {
      _zoomed = zoomed;
      widget.onZoomChanged?.call(zoomed);
    }
    setState(() {}); // Updates the zoom buttons.
  }

  void _animateTo(Matrix4 target) {
    _zoomTween = Matrix4Tween(
      begin: _transform.value,
      end: target,
    ).animate(CurvedAnimation(parent: _zoomAnim, curve: Curves.easeOut));
    _zoomAnim.forward(from: 0);
  }

  /// Zooms to [scale], keeping [focal] (in viewport coordinates) still.
  void _zoomTo(double scale, Offset focal) {
    scale = scale.clamp(_minScale, _maxScale);
    if (scale <= _minScale) {
      _animateTo(Matrix4.identity());
      return;
    }
    // Scene point currently under the focal point.
    final scene = _transform.toScene(focal);
    final m = Matrix4.identity()
      ..translateByDouble(
        focal.dx - scene.dx * scale,
        focal.dy - scene.dy * scale,
        0,
        1,
      )
      ..scaleByDouble(scale, scale, 1, 1);
    _animateTo(m);
  }

  void _zoomBy(double factor) {
    final size = MediaQuery.sizeOf(context);
    _zoomTo(_scale * factor, size.center(Offset.zero));
  }

  void _onDoubleTap() {
    if (_scale > _minScale + 0.01) {
      _animateTo(Matrix4.identity());
    } else {
      _zoomTo(_doubleTapScale, _lastTapDown);
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await saveAttachment(context, event);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _copy() async {
    setState(() => _copying = true);
    try {
      // Straight from the click (no await first), as web needs.
      await copyImageToClipboard(
        context,
        CopyableImage(
          load: () async => (await _full).bytes,
          name: event.mediaFileName.replaceFirst(RegExp(r'\.[^.]*$'), ''),
        ),
      );
    } finally {
      if (mounted) setState(() => _copying = false);
    }
  }

  /// Pixel size of the image on show, once decoded, so a tap can tell the
  /// image from the black bars around it.
  Size? _imageSize;
  final _sizeListeners = <Object>{};

  /// Area the viewer fills, from the last layout.
  Size _viewport = Size.zero;

  Widget _image(MatrixFile file, {bool full = false}) {
    final provider = MemoryImage(file.bytes);
    if (_sizeListeners.add(file.bytes)) {
      final stream = provider.resolve(ImageConfiguration.empty);
      late final ImageStreamListener listener;
      listener = ImageStreamListener((info, _) {
        stream.removeListener(listener);
        final size = Size(
          info.image.width.toDouble(),
          info.image.height.toDouble(),
        );
        info.dispose();
        if (mounted && size != _imageSize) {
          setState(() => _imageSize = size);
        }
      }, onError: (_, _) => stream.removeListener(listener));
      stream.addListener(listener);
    }
    final placeholder = widget.placeholder;
    return Image(
      image: provider,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      // Keep showing the chat's copy until the full image is decoded,
      // instead of a black frame in between.
      frameBuilder: full && placeholder != null
          ? (context, child, frame, sync) =>
                frame == null && !sync ? _placeholderImage(placeholder) : child
          : null,
      errorBuilder: (_, _, _) => const _Message(
        icon: Icons.broken_image_outlined,
        text: "This image can't be shown.",
      ),
    );
  }

  Widget _placeholderImage(Uint8List bytes) => Image.memory(
    bytes,
    fit: BoxFit.contain,
    gaplessPlayback: true,
    filterQuality: FilterQuality.medium,
    errorBuilder: (_, _, _) => const SizedBox.shrink(),
  );

  /// Whether [local] (a point in the viewer) is on the image itself, as
  /// zoomed and panned, rather than on the black around it. Null while the
  /// image isn't loaded.
  bool? _onImage(Offset local) {
    final image = _imageSize;
    if (image == null || _viewport.isEmpty) return null;
    return isOnFittedImage(image, _viewport, _transform.toScene(local));
  }

  /// A tap on the image shows or hides the buttons; a tap on the black
  /// around it closes the viewer.
  void _onTapUp(TapUpDetails d) {
    if (_onImage(d.localPosition) == false) {
      Navigator.of(context).maybePop();
    } else {
      setState(() => _chromeVisible = !_chromeVisible);
    }
  }

  /// [viewer] as the end of the flight from the chat: a box the image's
  /// shape, centred, so the picture grows straight into place.
  Widget _hero(Widget viewer) {
    final tag = widget.heroTag;
    final aspect = event.mediaAspectRatio;
    if (tag == null || aspect == null || aspect <= 0) return viewer;
    final placeholder = widget.placeholder;
    return Center(
      child: AspectRatio(
        aspectRatio: aspect,
        child: Hero(
          tag: tag,
          // The chat's copy, cropped like the chat crops it, shows during
          // the flight both ways, so the flight never waits for a decode.
          flightShuttleBuilder: placeholder == null
              ? null
              : (_, _, _, _, _) => Image.memory(
                  placeholder,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                ),
          child: viewer,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sender = event.senderFromMemoryOrFallback.calcDisplayname();
    final time = MaterialLocalizations.of(context)
        .formatMediumDate(event.originServerTs);

    final viewer = FutureBuilder<MatrixFile>(
      future: _full,
      builder: (context, full) {
        if (full.data != null) return _image(full.data!, full: true);
        if (full.hasError) {
          return _Message(
            icon: Icons.error_outline,
            text: "Couldn't load the image.",
            action: TextButton(
              onPressed: () => setState(() => _full = MediaCache.loadImage(event)),
              child: const Text('Retry'),
            ),
          );
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            if (widget.placeholder case final p?) _placeholderImage(p),
            if (_thumb != null)
              FutureBuilder<MatrixFile>(
                future: _thumb,
                builder: (context, thumb) => thumb.data == null
                    ? const SizedBox.shrink()
                    : _image(thumb.data!),
              ),
            const Center(
              child: CircularProgressIndicator(color: Colors.white70),
            ),
          ],
        );
      },
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
        const SingleActivator(LogicalKeyboardKey.equal): () => _zoomBy(1.5),
        const SingleActivator(LogicalKeyboardKey.add): () => _zoomBy(1.5),
        const SingleActivator(LogicalKeyboardKey.numpadAdd): () => _zoomBy(1.5),
        const SingleActivator(LogicalKeyboardKey.minus): () => _zoomBy(1 / 1.5),
        const SingleActivator(LogicalKeyboardKey.numpadSubtract): () =>
            _zoomBy(1 / 1.5),
        const SingleActivator(LogicalKeyboardKey.digit0): () =>
            _animateTo(Matrix4.identity()),
      },
      child: Focus(
        focusNode: widget.focusNode,
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: LayoutBuilder(
                  builder: (context, box) {
                    _viewport = box.biggest;
                    return GestureDetector(
                      onTapUp: _onTapUp,
                      onDoubleTapDown: (d) => _lastTapDown = d.localPosition,
                      onDoubleTap: _onDoubleTap,
                      child: InteractiveViewer(
                        transformationController: _transform,
                        minScale: _minScale,
                        maxScale: _maxScale,
                        panEnabled: _scale > _minScale + 0.01,
                        child: SizedBox.expand(child: _hero(viewer)),
                      ),
                    );
                  },
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: AnimatedOpacity(
                  opacity: _chromeVisible ? 1 : 0,
                  duration: const Duration(milliseconds: 150),
                  child: IgnorePointer(
                    ignoring: !_chromeVisible,
                    child: MediaTopBar(
                      title: event.mediaFileName,
                      subtitle: '$sender · $time',
                      actions: [
                        IconButton(
                          tooltip: 'Zoom out',
                          color: Colors.white,
                          onPressed: _scale > _minScale + 0.01
                              ? () => _zoomBy(1 / 1.5)
                              : null,
                          icon: const Icon(Icons.zoom_out),
                        ),
                        IconButton(
                          tooltip: 'Zoom in',
                          color: Colors.white,
                          onPressed: _scale < _maxScale - 0.01
                              ? () => _zoomBy(1.5)
                              : null,
                          icon: const Icon(Icons.zoom_in),
                        ),
                        _copying
                            ? const _BarSpinner()
                            : IconButton(
                                tooltip: 'Copy image',
                                color: Colors.white,
                                onPressed: _copy,
                                icon: const Icon(Icons.copy_rounded),
                              ),
                        _saving
                            ? const _BarSpinner()
                            : IconButton(
                                tooltip: 'Save',
                                color: Colors.white,
                                onPressed: _save,
                                icon: const Icon(Icons.download_rounded),
                              ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BarSpinner extends StatelessWidget {
  const _BarSpinner();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(14),
    child: SizedBox.square(
      dimension: 20,
      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
    ),
  );
}

class _Message extends StatelessWidget {
  final IconData icon;
  final String text;
  final Widget? action;

  const _Message({required this.icon, required this.text, this.action});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white70, size: 40),
          const SizedBox(height: 8),
          Text(text, style: const TextStyle(color: Colors.white70)),
          ?action,
        ],
      ),
    );
  }
}

/// Whether [scene] (a point in the viewer before zooming) falls on an image
/// of [image] pixels shown centred with [BoxFit.contain] in [viewport].
@visibleForTesting
bool isOnFittedImage(Size image, Size viewport, Offset scene) {
  final fitted = applyBoxFit(BoxFit.contain, image, viewport).destination;
  return Alignment.center
      .inscribe(fitted, Offset.zero & viewport)
      .contains(scene);
}
