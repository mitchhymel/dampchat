import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../emotes/image_packs.dart';
import '../media/gif_picker.dart';
import '../messages/emoji_picker.dart';
import '../settings/gif_provider_prefs.dart';
import '../theme/dampchat_theme.dart';

/// Which tab the composer's picker popover opens on.
enum ComposerPickerTab { gifs, emoji }

/// What was picked in the composer's popover.
sealed class ComposerPick {
  const ComposerPick();
}

class EmojiPick extends ComposerPick {
  final PickerItem item;
  const EmojiPick(this.item);
}

class GifPick extends ComposerPick {
  final PickedGif gif;
  const GifPick(this.gif);
}

/// Widest window that still gets the bottom sheets instead of the popover.
/// Matches the breakpoint the pickers themselves use.
const composerPopoverMinWidth = 600.0;

/// Opens the GIF and emoji pickers as one popover anchored just above the
/// composer and right-aligned to it (like Discord), with tabs to switch
/// between them. Wide windows only: phones keep [showEmojiPicker] and
/// [showGifPicker]'s bottom sheets.
///
/// [link] must be attached to the composer box with a
/// [CompositedTransformTarget], and [anchorKey] must be on the same box (to
/// measure how much room there is above it). Tapping outside or pressing
/// Escape closes it with null. [gifs] false hides the GIFs tab.
Future<ComposerPick?> showComposerPicker(
  BuildContext context, {
  required LayerLink link,
  required GlobalKey anchorKey,
  required Client client,
  required List<PackRef> packs,
  ComposerPickerTab tab = ComposerPickerTab.emoji,
  bool gifs = true,
}) async {
  final navigator = Navigator.of(context);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  if (gifs) await GifProviderPrefs.instance.ensureLoaded();
  if (!navigator.mounted) return null;
  return navigator.push(
    _ComposerPickerRoute(
      link: link,
      anchorKey: anchorKey,
      client: client,
      packs: packs,
      tab: gifs ? tab : ComposerPickerTab.emoji,
      gifs: gifs,
      capturedThemes: themes,
    ),
  );
}

class _ComposerPickerRoute extends PopupRoute<ComposerPick> {
  final LayerLink link;
  final GlobalKey anchorKey;
  final Client client;
  final List<PackRef> packs;
  final ComposerPickerTab tab;
  final bool gifs;
  final CapturedThemes capturedThemes;

  _ComposerPickerRoute({
    required this.link,
    required this.anchorKey,
    required this.client,
    required this.packs,
    required this.tab,
    required this.gifs,
    required this.capturedThemes,
  });

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => 'Close picker';

  @override
  Duration get transitionDuration => const Duration(milliseconds: 120);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 90);

  /// Gap between the popover and the composer, and the margin kept from
  /// the window's edges.
  static const _gap = 8.0;
  static const _maxWidth = 480.0;
  static const _maxHeight = 520.0;
  static const _minHeight = 200.0;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    // Room above the composer, measured on every build so a window resize
    // keeps the popover on screen.
    var above = _maxHeight;
    final box = anchorKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize && box.attached) {
      above = box.localToGlobal(Offset.zero).dy - padding.top - _gap * 2;
    }
    final height = math.max(_minHeight, math.min(_maxHeight, above));
    final width = math.min(_maxWidth, size.width - _gap * 2);
    return capturedThemes.wrap(
      Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            child: CompositedTransformFollower(
              link: link,
              showWhenUnlinked: false,
              targetAnchor: Alignment.topRight,
              followerAnchor: Alignment.bottomRight,
              offset: const Offset(0, -_gap),
              child: FadeTransition(
                opacity: animation,
                child: ScaleTransition(
                  alignment: Alignment.bottomRight,
                  scale: Tween(begin: 0.96, end: 1.0).animate(
                    CurvedAnimation(parent: animation, curve: Curves.easeOut),
                  ),
                  child: SizedBox(
                    width: width,
                    height: height,
                    child: ComposerPickerPopover(
                      client: client,
                      packs: packs,
                      initialTab: tab,
                      gifs: gifs,
                      onPicked: (pick) => Navigator.of(context).pop(pick),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The popover's contents: a row of tabs ("GIFs", "Emoji"), then the
/// chosen picker. Only the open tab is built, so the GIF provider isn't
/// called until its tab is shown.
class ComposerPickerPopover extends StatefulWidget {
  final Client client;
  final List<PackRef> packs;
  final ComposerPickerTab initialTab;
  final bool gifs;
  final ValueChanged<ComposerPick> onPicked;

  const ComposerPickerPopover({
    required this.client,
    required this.packs,
    required this.initialTab,
    required this.onPicked,
    this.gifs = true,
    super.key,
  });

  @override
  State<ComposerPickerPopover> createState() => _ComposerPickerPopoverState();
}

class _ComposerPickerPopoverState extends State<ComposerPickerPopover> {
  late ComposerPickerTab _tab = widget.initialTab;
  late final _sections = packSections(widget.packs);

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final radius = BorderRadius.circular(DampStyle.of(context).scaled(12));
    return Material(
      color: c.sidebar,
      elevation: 12,
      shadowColor: Colors.black54,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: c.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Row(
              children: [
                if (widget.gifs)
                  _TabPill(
                    label: 'GIFs',
                    selected: _tab == ComposerPickerTab.gifs,
                    onTap: () => setState(() => _tab = ComposerPickerTab.gifs),
                  ),
                _TabPill(
                  label: 'Emoji',
                  selected: _tab == ComposerPickerTab.emoji,
                  onTap: () => setState(() => _tab = ComposerPickerTab.emoji),
                ),
              ],
            ),
          ),
          Expanded(
            child: switch (_tab) {
              ComposerPickerTab.gifs => GifPicker(
                key: const ValueKey('gifs'),
                client: widget.client,
                onPicked: (gif) => widget.onPicked(GifPick(gif)),
              ),
              ComposerPickerTab.emoji => EmojiPicker(
                key: const ValueKey('emoji'),
                client: widget.client,
                extraSections: _sections,
                onPicked: (item) => widget.onPicked(EmojiPick(item)),
              ),
            },
          ),
        ],
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TabPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Semantics(
        selected: selected,
        button: true,
        child: TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(
            backgroundColor: selected ? c.selected : null,
            foregroundColor: selected ? c.text : c.muted,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            textStyle: const TextStyle(fontWeight: FontWeight.w600),
          ),
          child: Text(label),
        ),
      ),
    );
  }
}
