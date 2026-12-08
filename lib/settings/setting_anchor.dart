import 'package:material_ui/material_ui.dart';

import '../theme/dampchat_theme.dart';

/// Which setting Settings search jumped to. Put above a settings section;
/// the [SettingAnchor] whose id matches scrolls itself into view and flashes.
class SettingsHighlight extends InheritedWidget {
  /// The [SettingAnchor.id] to show, or null for none.
  final String? target;

  /// Changes on every jump, so picking the same result again flashes again.
  final int token;

  const SettingsHighlight({
    required this.target,
    required this.token,
    required super.child,
    super.key,
  });

  static SettingsHighlight? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsHighlight>();

  @override
  bool updateShouldNotify(SettingsHighlight old) =>
      old.target != target || old.token != token;
}

/// Marks one setting so Settings search can find it on screen. [id] must
/// match an entry in `settingEntries` (lib/settings/settings_registry.dart);
/// test/settings_search_test.dart checks the two stay in step.
class SettingAnchor extends StatefulWidget {
  final String id;
  final Widget child;

  const SettingAnchor({required this.id, required this.child, super.key});

  @override
  State<SettingAnchor> createState() => _SettingAnchorState();
}

class _SettingAnchorState extends State<SettingAnchor>
    with SingleTickerProviderStateMixin {
  late final _flash = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  /// The [SettingsHighlight.token] already shown, so a rebuild doesn't
  /// scroll back here again.
  int? _shown;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final h = SettingsHighlight.maybeOf(context);
    if (h == null || h.target != widget.id || h.token == _shown) return;
    _shown = h.token;
    // After layout, so the list knows where this setting is.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await Scrollable.ensureVisible(
        context,
        alignment: 0.25,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
      if (mounted) _flash.forward(from: 0);
    });
  }

  @override
  void dispose() {
    _flash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = DampColors.of(context).accent;
    return AnimatedBuilder(
      animation: _flash,
      builder: (context, child) {
        final t = _flash.value;
        // Hold fully lit for the first half, then fade out. Always the same
        // DecoratedBox, so the setting below keeps its state.
        final strength = t == 0 || t == 1
            ? 0.0
            : t < 0.5
            ? 1.0
            : 1 - (t - 0.5) / 0.5;
        return DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.14 * strength),
            border: Border.all(
              color: accent.withValues(alpha: 0.9 * strength),
              width: 2,
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: child,
        );
      },
      child: widget.child,
    );
  }
}
