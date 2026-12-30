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

/// Hosts [page] in a side panel with its own navigator, so pages it opens
/// (e.g. room settings' roles or background) slide in inside the panel
/// instead of covering the whole window. Pushed pages get a back arrow;
/// their app bars line up with the room header (48 px).
class SidePanelNavigator extends StatefulWidget {
  final WidgetBuilder page;

  const SidePanelNavigator({required this.page, super.key});

  @override
  State<SidePanelNavigator> createState() => _SidePanelNavigatorState();
}

class _SidePanelNavigatorState extends State<SidePanelNavigator> {
  final _navigator = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        appBarTheme: theme.appBarTheme.copyWith(
          toolbarHeight: 48,
          titleTextStyle: theme.textTheme.titleMedium?.copyWith(
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      // Escape on a pushed page goes back to the page under it.
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () {
            final nav = _navigator.currentState;
            if (nav != null && nav.canPop()) {
              nav.pop();
              return;
            }
            final panel = SidePanelScope.maybeOf(context);
            (panel?.onBack ?? panel?.onClose)?.call();
          },
        },
        // A page's route hides everything painted before it from screen
        // readers; the container keeps that inside the panel, so the chat
        // and room list stay reachable.
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          child: ClipRect(
            child: Navigator(
              key: _navigator,
              onGenerateInitialRoutes: (navigator, initialRoute) => [
                MaterialPageRoute(builder: widget.page),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
