import 'package:material_ui/material_ui.dart';

import '../theme/dampchat_theme.dart';
import 'sidebar_prefs.dart';

/// How far past the narrowest (or the rail) a drag must go before the
/// sidebar snaps collapsed (or open).
const _snapDistance = 70.0;

/// The strip between the room list and the chat. Drag it to resize the
/// list; drag well past the narrowest to collapse it to the rail, and drag
/// the rail out to open it again. Double-click resets the width.
class SidebarResizeHandle extends StatefulWidget {
  /// The sidebar's width as laid out now.
  final double width;

  /// The widest it may go in this window.
  final double maxWidth;

  const SidebarResizeHandle({
    required this.width,
    required this.maxWidth,
    super.key,
  });

  @override
  State<SidebarResizeHandle> createState() => _SidebarResizeHandleState();
}

class _SidebarResizeHandleState extends State<SidebarResizeHandle> {
  bool _hover = false;
  bool _dragging = false;

  /// Where the drag would put the edge, before clamping and snapping.
  double _raw = 0;

  void _start(DragStartDetails _) {
    setState(() => _dragging = true);
    _raw = widget.width;
  }

  void _update(DragUpdateDetails d) {
    _raw += d.delta.dx;
    final collapsed = SidebarPrefs.collapsed.value;
    if (collapsed) {
      if (_raw > SidebarPrefs.railWidth + _snapDistance) {
        SidebarPrefs.setWidth(
          _raw.clamp(SidebarPrefs.minWidth, widget.maxWidth),
        );
        SidebarPrefs.setCollapsed(false);
      }
    } else if (_raw < SidebarPrefs.minWidth - _snapDistance) {
      SidebarPrefs.setCollapsed(true);
    } else {
      SidebarPrefs.setWidth(_raw.clamp(SidebarPrefs.minWidth, widget.maxWidth));
    }
  }

  void _end([DragEndDetails? _]) {
    setState(() => _dragging = false);
    SidebarPrefs.saveWidth();
  }

  void _reset() {
    SidebarPrefs.setWidth(SidebarPrefs.defaultWidth);
    SidebarPrefs.saveWidth();
    if (SidebarPrefs.collapsed.value) SidebarPrefs.setCollapsed(false);
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final active = _hover || _dragging;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: _start,
        onHorizontalDragUpdate: _update,
        onHorizontalDragEnd: _end,
        onHorizontalDragCancel: _end,
        onDoubleTap: _reset,
        // Wide enough to grab with a finger on a tablet; the line in the
        // middle is what shows.
        child: Container(
          width: 9,
          color: c.chat,
          alignment: Alignment.center,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: active ? 3 : 1,
            color: active ? c.accent : c.divider,
          ),
        ),
      ),
    );
  }
}
