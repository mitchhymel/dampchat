import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Width of a room panel (media, pins, threads) beside the chat.
const roomPanelWidth = 380.0;

/// Tells a page that it is showing as a panel right of the chat (wide
/// layouts) instead of as a full-screen route, and how to close it.
class SidePanelScope extends InheritedWidget {
  /// Closes the whole right side.
  final VoidCallback onClose;

  /// Returns to the panel underneath (e.g. from a thread to the threads
  /// list or search). Null when this is the only panel.
  final VoidCallback? onBack;

  const SidePanelScope({
    required this.onClose,
    this.onBack,
    required super.child,
    super.key,
  });

  static SidePanelScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SidePanelScope>();

  /// Whether [context] is inside a side panel.
  static bool isPanel(BuildContext context) => maybeOf(context) != null;

  @override
  bool updateShouldNotify(SidePanelScope old) =>
      old.onClose != onClose || old.onBack != onBack;
}

/// An [AppBar] for a page that can also be a side panel. As a panel it
/// lines up with the room header (48 px), shows a back arrow only when
/// there is a panel underneath, and ends with a close button.
AppBar sidePanelAppBar(
  BuildContext context, {
  required Widget title,
  required Color backgroundColor,
  List<Widget> actions = const [],
  PreferredSizeWidget? bottom,
  String closeTooltip = 'Close panel',
}) {
  final panel = SidePanelScope.maybeOf(context);
  if (panel == null) {
    return AppBar(
      backgroundColor: backgroundColor,
      title: title,
      actions: actions,
      bottom: bottom,
    );
  }
  return AppBar(
    backgroundColor: backgroundColor,
    automaticallyImplyLeading: false,
    toolbarHeight: 48,
    titleSpacing: panel.onBack == null ? 16 : 0,
    leading: panel.onBack == null
        ? null
        : IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back),
            onPressed: panel.onBack,
          ),
    title: title,
    // Matches the search and inbox panels' titles.
    titleTextStyle: Theme.of(context).textTheme.titleMedium
        ?.copyWith(fontSize: 17, fontWeight: FontWeight.w700),
    bottom: bottom,
    actions: [
      ...actions,
      IconButton(
        tooltip: closeTooltip,
        icon: const Icon(Icons.keyboard_double_arrow_right),
        onPressed: panel.onClose,
      ),
    ],
  );
}

/// Escape inside a panel goes back one panel, or closes the last one.
class SidePanelEscape extends StatelessWidget {
  final Widget child;

  const SidePanelEscape({required this.child, super.key});

  @override
  Widget build(BuildContext context) {
    final panel = SidePanelScope.maybeOf(context);
    if (panel == null) return child;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape):
            panel.onBack ?? panel.onClose,
      },
      child: child,
    );
  }
}
