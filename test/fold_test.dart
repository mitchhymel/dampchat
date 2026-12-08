import 'dart:ui';

import 'package:dampchat/widgets/fold.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const size = Size(1114, 720);

  DisplayFeature feature(
    Rect bounds, {
    DisplayFeatureType type = DisplayFeatureType.hinge,
    DisplayFeatureState state = DisplayFeatureState.unknown,
  }) => DisplayFeature(bounds: bounds, type: type, state: state);

  test('a Surface Duo style hinge splits the window around it', () {
    final fold = VerticalFold.find([
      feature(const Rect.fromLTWH(540, 0, 34, 720)),
    ], size);
    expect(fold, const VerticalFold(540, 34));
    expect(fold!.right, 574);
  });

  test('a flat or half-open fold splits at the fold line', () {
    for (final state in [
      DisplayFeatureState.postureFlat,
      DisplayFeatureState.postureHalfOpened,
    ]) {
      final fold = VerticalFold.find([
        feature(
          const Rect.fromLTWH(420, 0, 0, 700),
          type: DisplayFeatureType.fold,
          state: state,
        ),
      ], const Size(840, 700));
      expect(fold, const VerticalFold(420, 0));
    }
  });

  test('horizontal folds, cutouts and lopsided splits are ignored', () {
    expect(
      VerticalFold.find([
        feature(
          const Rect.fromLTWH(0, 360, 1114, 0),
          type: DisplayFeatureType.fold,
        ),
      ], size),
      isNull,
    );
    expect(
      VerticalFold.find([
        feature(
          const Rect.fromLTWH(500, 0, 100, 40),
          type: DisplayFeatureType.cutout,
        ),
      ], size),
      isNull,
    );
    // Only 200 px left of the hinge: too narrow for a room list.
    expect(
      VerticalFold.find([feature(const Rect.fromLTWH(200, 0, 0, 720))], size),
      isNull,
    );
  });

  test('no display features means no fold', () {
    expect(VerticalFold.find(const [], size), isNull);
  });

  testWidgets('OnePane keeps a page on one screen of a hinged device', (
    tester,
  ) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.displayFeatures = [
      const DisplayFeature(
        bounds: Rect.fromLTWH(540, 0, 34, 720),
        type: DisplayFeatureType.hinge,
        state: DisplayFeatureState.unknown,
      ),
    ];
    addTearDown(tester.view.reset);
    const key = Key('page');
    await tester.pumpWidget(
      const MaterialApp(
        home: OnePane(child: SizedBox.expand(key: key)),
      ),
    );
    final rect = tester.getRect(find.byKey(key));
    expect(rect.right, lessThanOrEqualTo(540));
    expect(rect.width, 540);
  });

  testWidgets('OnePane changes nothing without a hinge', (tester) async {
    const key = Key('page');
    await tester.pumpWidget(
      const MaterialApp(
        home: OnePane(child: SizedBox.expand(key: key)),
      ),
    );
    expect(
      tester.getSize(find.byKey(key)),
      tester.view.physicalSize / tester.view.devicePixelRatio,
    );
  });
}
