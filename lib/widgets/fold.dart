import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:material_ui/material_ui.dart';

/// Narrowest each side of a fold may be for the app to split there.
const minFoldPaneWidth = 280.0;

/// A vertical fold or hinge running top to bottom across the window: a
/// foldable opened like a book (Pixel Fold, Galaxy Z Fold, iPhone Duo) or a
/// dual-screen phone spanned across both screens (Surface Duo).
@immutable
class VerticalFold {
  /// Where the left pane ends (the fold's or hinge's left edge).
  final double left;

  /// Width of the hinge: 0 for a fold in one flexible screen, the gap
  /// between the screens for a hinge. Nothing should sit in it.
  final double width;

  const VerticalFold(this.left, this.width);

  /// Where the right pane starts.
  double get right => left + width;

  @override
  bool operator ==(Object other) =>
      other is VerticalFold && other.left == left && other.width == width;

  @override
  int get hashCode => Object.hash(left, width);

  @override
  String toString() => 'VerticalFold($left, $width)';

  /// The fold or hinge splitting [context]'s window into a left and a right
  /// pane, if there is one and both panes are at least [minFoldPaneWidth].
  static VerticalFold? of(BuildContext context) {
    final mq = MediaQuery.of(context);
    return find(mq.displayFeatures, mq.size);
  }

  /// [of] for a window of [size] with [features] (logical pixels).
  static VerticalFold? find(Iterable<DisplayFeature> features, Size size) {
    for (final f in features) {
      if (f.type == DisplayFeatureType.cutout ||
          f.type == DisplayFeatureType.unknown) {
        continue;
      }
      final b = f.bounds;
      // Runs the full height, and is taller than wide (a vertical line).
      final spans = b.top <= 1 && b.bottom >= size.height - 1;
      if (!spans || b.width > b.height) continue;
      // A hinge always splits. A fold splits too, flat or half open: the
      // two halves read as two pages either way.
      final left = b.left.clamp(0.0, size.width);
      final right = b.right.clamp(0.0, size.width);
      if (left < minFoldPaneWidth || size.width - right < minFoldPaneWidth) {
        continue;
      }
      return VerticalFold(left, right - left);
    }
    return null;
  }
}

/// Window feature to pretend there is a fold, for trying the dual-pane
/// layout on a desktop or web build:
/// `--dart-define=SIMULATE_FOLD=fold` (a fold down the middle) or
/// `--dart-define=SIMULATE_FOLD=hinge` (a 34 px hinge, like a Surface Duo).
const _simulateFold = String.fromEnvironment('SIMULATE_FOLD');

/// Adds the simulated fold from `--dart-define=SIMULATE_FOLD` to [data].
/// Returns [data] unchanged in normal builds.
MediaQueryData withSimulatedFold(MediaQueryData data) {
  if (_simulateFold.isEmpty) return data;
  final hinge = _simulateFold == 'hinge';
  final w = hinge ? 34.0 : 0.0;
  final left = (data.size.width - w) / 2;
  return data.copyWith(
    displayFeatures: [
      ...data.displayFeatures,
      DisplayFeature(
        bounds: Rect.fromLTWH(left, 0, w, data.size.height),
        type: hinge ? DisplayFeatureType.hinge : DisplayFeatureType.fold,
        state: hinge
            ? DisplayFeatureState.unknown
            : DisplayFeatureState.postureHalfOpened,
      ),
    ],
  );
}

/// Keeps [child] on one screen of a dual-screen device spanned across both
/// (a physical hinge, like a Surface Duo), so nothing sits in the gap; the
/// other screen shows the background. Elsewhere, [child] as is.
class OnePane extends StatelessWidget {
  final Widget child;

  const OnePane({required this.child, super.key});

  /// A display feature content can't cross: a hinge or gap with width.
  static bool hasHinge(MediaQueryData mq) =>
      mq.displayFeatures.any((f) => f.bounds.shortestSide > 0);

  @override
  Widget build(BuildContext context) {
    if (!hasHinge(MediaQuery.of(context))) return child;
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: DisplayFeatureSubScreen(child: child),
    );
  }
}

/// The default page transitions, with every pushed page (settings, media,
/// profiles) kept on one screen of a spanned dual-screen device.
PageTransitionsTheme onePanePageTransitions() => PageTransitionsTheme(
  builders: {
    for (final e in const PageTransitionsTheme().builders.entries)
      e.key: _OnePaneTransitions(e.value),
  },
);

class _OnePaneTransitions extends PageTransitionsBuilder {
  final PageTransitionsBuilder inner;

  const _OnePaneTransitions(this.inner);

  @override
  Duration get transitionDuration => inner.transitionDuration;

  @override
  Duration get reverseTransitionDuration => inner.reverseTransitionDuration;

  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      inner.delegatedTransition;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // The home layout splits itself around the hinge.
    final page = route.isFirst ? child : OnePane(child: child);
    // Reduce motion: pages just appear.
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return page;
    return inner.buildTransitions(
      route,
      context,
      animation,
      secondaryAnimation,
      page,
    );
  }
}
