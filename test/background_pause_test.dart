import 'package:dampchat/desktop/background_pause.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => BackgroundPause.enabled.value = true);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  Future<BuildContext> pump(WidgetTester tester) async {
    late BuildContext inner;
    await tester.pumpWidget(
      BackgroundAnimationPause(
        child: Builder(
          builder: (context) {
            inner = context;
            return const SizedBox();
          },
        ),
      ),
    );
    return inner;
  }

  bool ticking(BuildContext context) => TickerMode.valuesOf(context).enabled;

  testWidgets('desktop: animations stop while the window is not active', (
    tester,
  ) async {
    BackgroundPause.enabled.value = true;
    final context = await pump(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(ticking(context), isTrue);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(ticking(context), isFalse);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(ticking(context), isTrue);
  }, variant: windows);

  testWidgets('turning the setting off keeps animations running', (
    tester,
  ) async {
    BackgroundPause.enabled.value = false;
    final context = await pump(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(ticking(context), isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }, variant: windows);

  testWidgets('phones are left alone', (tester) async {
    BackgroundPause.enabled.value = true;
    final context = await pump(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(ticking(context), isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
