import 'package:dampchat/settings/emote_size_prefs.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('match text size keeps the old 24 px base, scaled by headings', () {
    expect(EmoteSizePrefs.inTextHeight(fixed: null, textScale: 2), 24);
    expect(
      EmoteSizePrefs.inTextHeight(fixed: null, textScale: 1, scale: 1.5),
      36,
    );
  });

  test('a fixed size divides out the text scale', () {
    expect(EmoteSizePrefs.inTextHeight(fixed: 48, textScale: 2), 24);
    expect(EmoteSizePrefs.inTextHeight(fixed: 48, textScale: 0.5), 96);
  });

  // Flutter scales widgets inside text by the text scaler. A fixed emoji
  // size must come out the same on screen whatever the text size is.
  for (final scale in [0.6, 1.0, 2.3]) {
    testWidgets('a widget in text renders at the fixed size (x$scale)', (
      tester,
    ) async {
      const fixed = 40.0;
      const key = Key('emote');
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: Builder(
                builder: (context) {
                  final textScale =
                      MediaQuery.textScalerOf(context).scale(100) / 100;
                  final h = EmoteSizePrefs.inTextHeight(
                    fixed: fixed,
                    textScale: textScale,
                  );
                  return Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(text: 'hi '),
                        WidgetSpan(
                          child: SizedBox(key: key, width: h, height: h),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      final box = tester.getRect(find.byKey(key));
      expect(box.height, closeTo(fixed, 0.01));
    });
  }
}
