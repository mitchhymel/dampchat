import 'package:dampchat/messages/reaction_bar.dart';
import 'package:dampchat/messages/recent_emoji.dart';
import 'package:dampchat/settings/reaction_bar_setting.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/src/utils/cached_stream_controller.dart';

_FakeClient _client({Map<String, Object?>? bar}) {
  final client = _FakeClient();
  void put(String type, Map<String, Object?> content) =>
      client.accountData[type] = BasicEvent(type: type, content: content);
  put(recentEmojiType, {
    'recent_emoji': [
      ['🔥', 1],
      ['👍', 5],
      ['🎉', 2],
    ],
  });
  put(recentReactionsType, {
    'recent': ['🔥', 'mxc://example.org/cat', '👍'],
  });
  if (bar != null) put(reactionBarType, bar);
  return client;
}

void main() {
  test('default mode keeps the last used 3 on desktop', () {
    final client = _client();
    final bar = ReactionBar.of(client);
    expect(bar.useChosen, isFalse);
    expect(
      [for (final e in bar.hover(client)) e.key],
      ['🔥', 'mxc://example.org/cat', '👍'],
    );
    // Picks start from the most used emoji, padded with the defaults.
    expect(bar.chosen, hasLength(reactionBarSize));
    expect(bar.chosen.first.key, '👍');
  });

  test('chosen mode shows the first 3 picks on desktop, keeps shortcodes', () {
    final client = _client(
      bar: {
        'mode': 'chosen',
        'emoji': [
          {'key': 'mxc://example.org/dog', 'shortcode': 'dog'},
          {'key': '🍕'},
          {'key': '🍕'}, // duplicates dropped
          {'key': '🌮'},
          {'key': '🍔'},
        ],
      },
    );
    final bar = ReactionBar.of(client);
    expect(bar.useChosen, isTrue);
    expect(bar.chosen, hasLength(reactionBarSize));
    final hover = bar.hover(client);
    expect(
      [for (final e in hover) e.key],
      ['mxc://example.org/dog', '🍕', '🌮'],
    );
    expect(hover.first.shortcode, 'dog');
    // Missing slots filled from the most used.
    expect(bar.chosen[4].key, '👍');
  });

  test('picking an emoji already in the bar swaps the two', () {
    final bar = ReactionBar.of(_client());
    final third = bar.chosen[2];
    final next = bar.withSlot(0, third);
    expect(next.chosen[0], third);
    expect(next.chosen[2], bar.chosen[0]);
    expect(next.chosen.toSet(), hasLength(reactionBarSize));
    expect(
      ReactionBar.fromContent(next.toJson(), _client()).chosen,
      next.chosen,
    );
  });

  testWidgets('setting shows the 6 slots only when choosing', (tester) async {
    final client = _client(bar: {'mode': 'chosen'});
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDampTheme(Brightness.dark),
        home: Scaffold(
          body: ListView(children: [ReactionBarSetting(client: client)]),
        ),
      ),
    );
    expect(find.text('Choose my own'), findsOneWidget);
    expect(find.byTooltip('Change 👍'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is Tooltip && (w.message ?? '').startsWith('Change '),
      ),
      findsNWidgets(reactionBarSize),
    );

    client.accountData[reactionBarType] = BasicEvent(
      type: reactionBarType,
      content: {'mode': 'auto'},
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDampTheme(Brightness.dark),
        home: Scaffold(
          body: ListView(
            children: [ReactionBarSetting(key: UniqueKey(), client: client)],
          ),
        ),
      ),
    );
    expect(find.byTooltip('Change 👍'), findsNothing);
  });
}

class _FakeClient extends Fake implements Client {
  @override
  final Map<String, BasicEvent> accountData = {};

  @override
  final CachedStreamController<SyncUpdate> onSync = CachedStreamController();
}
