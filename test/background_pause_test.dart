import 'package:dampchat/desktop/background_pause.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => BackgroundPause.enabled.value = true);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  late BuildContext outer;
  late BuildContext inner;

  /// [outer] is under the app-wide pause only; [inner] is also under a
  /// [PauseInBackground]. [spinner] adds a never-ending animation.
  Future<void> pump(
    WidgetTester tester, {
    bool spinner = false,
    ValueNotifier<int>? data,
  }) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: BackgroundAnimationPause(
          child: Column(
            children: [
              Builder(
                builder: (context) {
                  outer = context;
                  return const SizedBox();
                },
              ),
              PauseInBackground(
                child: Builder(
                  builder: (context) {
                    inner = context;
                    return const SizedBox();
                  },
                ),
              ),
              if (spinner)
                const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(),
                ),
              if (data != null)
                ValueListenableBuilder<int>(
                  valueListenable: data,
                  builder: (_, v, _) => Text('$v'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  bool ticking(BuildContext context) => TickerMode.valuesOf(context).enabled;

  void lifecycle(WidgetTester tester, AppLifecycleState s) =>
      tester.binding.handleAppLifecycleStateChanged(s);

  testWidgets('desktop: only looping animations stop while inactive', (
    tester,
  ) async {
    BackgroundPause.enabled.value = true;
    await pump(tester);
    lifecycle(tester, AppLifecycleState.resumed);
    await tester.pump();
    expect(BackgroundPause.paused.value, isFalse);
    expect(ticking(inner), isTrue);

    lifecycle(tester, AppLifecycleState.inactive);
    await tester.pump();
    expect(BackgroundPause.paused.value, isTrue);
    expect(ticking(inner), isFalse);
    // The rest of the app keeps animating, so it still updates.
    expect(ticking(outer), isTrue);

    lifecycle(tester, AppLifecycleState.resumed);
    await tester.pump();
    expect(BackgroundPause.paused.value, isFalse);
    expect(ticking(inner), isTrue);
  }, variant: windows);

  testWidgets('something that never stops animating gets paused, and new '
      'data unpauses it', (tester) async {
    BackgroundPause.enabled.value = true;
    final data = ValueNotifier(0);
    await pump(tester, spinner: true, data: data);
    lifecycle(tester, AppLifecycleState.inactive);
    await tester.pump();
    expect(ticking(outer), isTrue);

    // The spinner keeps drawing frames for a few seconds.
    for (var i = 0; i < 300; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(ticking(outer), isFalse);
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.binding.hasScheduledFrame, isFalse);

    // A new message arrives a while later.
    await tester.pump(const Duration(seconds: 30));
    data.value = 1;
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.text('1'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 16));
    expect(ticking(outer), isTrue);

    lifecycle(tester, AppLifecycleState.resumed);
    await tester.pump();
    expect(ticking(outer), isTrue);
    await tester.pumpWidget(const SizedBox());
  }, variant: windows);

  testWidgets('turning the setting off keeps animations running', (
    tester,
  ) async {
    BackgroundPause.enabled.value = false;
    await pump(tester);
    lifecycle(tester, AppLifecycleState.inactive);
    await tester.pump();
    expect(BackgroundPause.paused.value, isFalse);
    expect(ticking(inner), isTrue);
    lifecycle(tester, AppLifecycleState.resumed);
  }, variant: windows);

  testWidgets('phones are left alone', (tester) async {
    BackgroundPause.enabled.value = true;
    await pump(tester);
    lifecycle(tester, AppLifecycleState.inactive);
    await tester.pump();
    expect(BackgroundPause.paused.value, isFalse);
    expect(ticking(inner), isTrue);
    lifecycle(tester, AppLifecycleState.resumed);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
