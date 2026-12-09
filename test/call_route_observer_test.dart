import 'package:dampchat/calls/call_page.dart';
import 'package:dampchat/calls/call_pip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('call screen counts as showing under dialogs, not under pages', (
    tester,
  ) async {
    final nav = GlobalKey<NavigatorState>();
    final observer = CallRouteObserver.instance;
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        navigatorObservers: [observer],
        home: const Text('home'),
      ),
    );
    expect(observer.callShowing.value, isFalse);
    expect(observer.atHome.value, isTrue);

    nav.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Text('call'),
        settings: const RouteSettings(name: CallPage.routeName),
      ),
    );
    await tester.pumpAndSettle();
    expect(observer.callShowing.value, isTrue);

    // A sheet over the call screen: still on the call.
    showModalBottomSheet<void>(
      context: nav.currentState!.overlay!.context,
      builder: (_) => const Text('sheet'),
    );
    await tester.pumpAndSettle();
    expect(observer.callShowing.value, isTrue);
    nav.currentState!.pop();
    await tester.pumpAndSettle();

    // Another page on top: the floating window shows.
    nav.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Text('room')),
    );
    await tester.pumpAndSettle();
    expect(observer.callShowing.value, isFalse);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(observer.callShowing.value, isTrue);

    expect(observer.atHome.value, isFalse);

    // Back to chat.
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(observer.callShowing.value, isFalse);
    expect(observer.atHome.value, isTrue);
  });
}
