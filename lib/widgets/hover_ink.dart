import 'package:material_ui/material_ui.dart';

import '../theme/dampchat_theme.dart';

/// The hand cursor for anything clickable, and the plain arrow when it is
/// disabled.
///
/// Material's own default (adaptiveClickable) shows the hand only on the web
/// and the plain arrow on Windows, macOS and Linux. Mitch wants the hand on
/// desktop too, so the theme sets this on every button type and custom tap
/// targets pass it to their InkWell.
const WidgetStateMouseCursor clickCursor = WidgetStateMouseCursor.resolveWith(
  _clickCursor,
  debugDescription: 'clickCursor',
);

MouseCursor _clickCursor(Set<WidgetState> states) =>
    states.contains(WidgetState.disabled)
    ? SystemMouseCursors.basic
    : SystemMouseCursors.click;

/// Shows the hand cursor over [child]. For a [PopupMenuButton]'s custom
/// child, whose own InkWell takes no cursor, wrap the child in this: the
/// innermost cursor wins.
class ClickCursor extends StatelessWidget {
  final Widget child;
  const ClickCursor({required this.child, super.key});

  @override
  Widget build(BuildContext context) =>
      MouseRegion(cursor: SystemMouseCursors.click, child: child);
}

/// A tappable area that shows it can be clicked: the hand cursor on desktop
/// and web, plus the theme's hover colour under the mouse.
///
/// A plain [InkWell] paints its hover and splash on the nearest [Material]
/// ancestor, which is hidden whenever a coloured box sits between them (the
/// room list and the profile row both have one), so nothing showed on hover.
/// This brings its own transparent [Material] so the highlight is always
/// visible, and sets the click cursor explicitly.
class HoverInk extends StatelessWidget {
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final GestureTapUpCallback? onSecondaryTapUp;
  final BorderRadius borderRadius;
  final Widget child;

  const HoverInk({
    required this.onTap,
    required this.child,
    this.onLongPress,
    this.onSecondaryTapUp,
    this.borderRadius = const BorderRadius.all(Radius.circular(6)),
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Material(
      type: MaterialType.transparency,
      borderRadius: borderRadius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: borderRadius,
        mouseCursor: clickCursor,
        hoverColor: c.hover,
        highlightColor: c.selected.withValues(alpha: 0.6),
        onTap: onTap,
        onLongPress: onLongPress,
        onSecondaryTapUp: onSecondaryTapUp,
        child: child,
      ),
    );
  }
}

/// Wraps a [PopupMenuButton] that has a custom child so its hover shows
/// (same reason as [HoverInk]) and uses the theme's hover colour.
class HoverMenuScope extends StatelessWidget {
  final BorderRadius borderRadius;
  final Widget child;

  const HoverMenuScope({
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(6)),
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Theme(
      data: Theme.of(context).copyWith(hoverColor: c.hover),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: borderRadius,
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}
