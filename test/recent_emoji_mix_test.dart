import 'package:dampchat/emotes/emote_cache.dart';
import 'package:dampchat/messages/emoji_picker.dart';
import 'package:dampchat/messages/recent_emoji.dart';
import 'package:dampchat/settings/emoji_picker_prefs.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

PickerItem _emote(String code) => PickerItem(
  key: 'mxc://example.org/$code',
  label: ':$code:',
  image: Uri.parse('mxc://example.org/$code'),
  shortcode: code,
);

_FakeClient _client() {
  final client = _FakeClient();
  void put(String type, Map<String, Object?> content) =>
      client.accountData[type] = BasicEvent(type: type, content: content);
  put(recentEmojiType, {
    'recent_emoji': [
      ['👍', 3],
      ['🎉', 1],
      ['🔥', 1],
    ],
  });
  put(recentEmotesType, {
    'recent_emotes': [
      ['mxc://example.org/cat', 2],
      ['mxc://example.org/dog', 1],
    ],
  });
  // The latest two, in true order.
  put(recentReactionsType, {
    'recent': ['mxc://example.org/cat', '👍'],
  });
  return client;
}

void main() {
  // The fake homeserver has no emoji files: fail at once, no retry timers.
  setUp(() => EmoteCache.retryDelays = const []);

  test('recently used mixes custom and Unicode, latest order first', () {
    expect(recentlyUsedEmoji(_client()), [
      'mxc://example.org/cat',
      '👍',
      // Past the mixed list, the two lists take turns.
      '🎉',
      'mxc://example.org/dog',
      '🔥',
    ]);
  });

  test('MixedEmojiWrap sizes cells by the chosen option', () {
    double size(RecentEmojiSizing sizing, bool custom) => MixedEmojiWrap(
      width: 384,
      count: 1,
      isCustom: (_) => custom,
      customColumns: 4,
      systemColumns: 8,
      sizing: sizing,
      cell: (_, _) => const SizedBox(),
    ).sizeOf(0);
    const s = 384 / 8, c = 384 / 4;
    expect(size(RecentEmojiSizing.customAsSystem, true), closeTo(s, 0.02));
    expect(size(RecentEmojiSizing.customAsSystem, false), closeTo(s, 0.02));
    expect(size(RecentEmojiSizing.systemAsCustom, true), closeTo(c, 0.02));
    expect(size(RecentEmojiSizing.systemAsCustom, false), closeTo(c, 0.02));
    expect(size(RecentEmojiSizing.ownSizes, true), closeTo(c, 0.02));
    expect(size(RecentEmojiSizing.ownSizes, false), closeTo(s, 0.02));
  });

  testWidgets('Recently used tab shows custom emoji in order at set sizes', (
    tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildDampTheme(Brightness.dark),
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 460,
            child: EmojiPicker(
              client: _client(),
              onPicked: (_) {},
              extraSections: [
                PickerSection(
                  title: 'My pack',
                  icon: Icons.emoji_emotions_outlined,
                  items: [_emote('cat'), _emote('dog')],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    List<String> shown() => [
      for (final t in tester.widgetList<Tooltip>(
        find.descendant(
          of: find.byType(MixedEmojiWrap),
          matching: find.byType(Tooltip),
        ),
      ))
        t.message!,
    ];
    expect(shown(), [':cat:', ':+1:', ':tada:', ':dog:', ':fire:']);

    Size cellOf(String label) => tester.getSize(
      find
          .ancestor(of: find.byTooltip(label), matching: find.byType(SizedBox))
          .first,
    );
    // Default: custom at system size (8 per row in 384 px).
    expect(cellOf(':cat:').width, closeTo(48, 0.1));
    expect(cellOf(':+1:').width, closeTo(48, 0.1));

    await EmojiPickerPrefs.setRecentSizing(RecentEmojiSizing.ownSizes);
    await tester.pump();
    expect(cellOf(':cat:').width, closeTo(64, 0.1)); // 6 per row
    expect(cellOf(':+1:').width, closeTo(48, 0.1));

    await EmojiPickerPrefs.setRecentSizing(RecentEmojiSizing.systemAsCustom);
    await tester.pump();
    expect(cellOf(':+1:').width, closeTo(64, 0.1));
  });
}

class _FakeClient extends Fake implements Client {
  @override
  final Map<String, BasicEvent> accountData = {};
}
