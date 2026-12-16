import 'package:dampchat/emotes/emote_cache.dart';
import 'package:dampchat/messages/emoji_picker.dart';
import 'package:dampchat/settings/emoji_picker_prefs.dart';
import 'package:dampchat/messages/recent_emoji.dart';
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

void main() {
  // The fake homeserver has no emoji files: fail at once, no retry timers.
  setUp(() => EmoteCache.retryDelays = const []);

  final items = [_emote('Zebra'), _emote('apple'), _emote('mango')];
  List<String> codes(List<PickerItem> l) => [for (final i in l) i.shortcode!];

  test('alphabetical sorts by shortcode, ignoring case', () {
    expect(codes(sortEmotes(items, EmoteSort.alphabetical)), [
      'apple',
      'mango',
      'Zebra',
    ]);
  });

  test('recently used puts used ones first by recency, rest A to Z', () {
    final sorted = sortEmotes(
      items,
      EmoteSort.recent,
      recent: ['mxc://example.org/mango', 'mxc://other/gone'],
    );
    expect(codes(sorted), ['mango', 'apple', 'Zebra']);
  });

  test('most used puts higher counts first, ties by recency, rest A to Z', () {
    final four = [...items, _emote('kiwi')];
    final sorted = sortEmotes(
      four,
      EmoteSort.mostUsed,
      recent: [
        'mxc://example.org/mango',
        'mxc://example.org/kiwi',
        'mxc://example.org/Zebra',
      ],
      counts: {
        'mxc://example.org/mango': 2,
        'mxc://example.org/kiwi': 2,
        'mxc://example.org/Zebra': 9,
      },
    );
    expect(codes(sorted), ['Zebra', 'mango', 'kiwi', 'apple']);
  });

  test('recently used with no history is alphabetical', () {
    expect(codes(sortEmotes(items, EmoteSort.recent)), [
      'apple',
      'mango',
      'Zebra',
    ]);
  });

  testWidgets('picker sorts a pack by recent use, switchable to A to Z', (
    tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = _FakeClient();
    client.accountData[recentEmotesType] = BasicEvent(
      type: recentEmotesType,
      content: {
        'recent_emotes': [
          ['mxc://example.org/mango', 1],
        ],
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDampTheme(Brightness.dark),
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 460,
            child: EmojiPicker(
              client: client,
              onPicked: (_) {},
              extraSections: [
                PickerSection(
                  title: 'My pack',
                  icon: Icons.emoji_emotions_outlined,
                  items: items,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    // Used custom emoji now open the picker on "Recently used"; go to the
    // pack's own tab.
    await tester.tap(find.byTooltip('My pack'));
    await tester.pump();

    List<String> shown() => [
      for (final t in tester.widgetList<Tooltip>(find.byType(Tooltip)))
        if (t.message case final m? when m.startsWith(':')) m,
    ];
    expect(find.text('My pack'), findsOneWidget);
    expect(shown(), [':mango:', ':apple:', ':Zebra:']);

    await tester.tap(find.text('Recently used'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<EmoteSort>, 'Alphabetical'),
    );
    await tester.pumpAndSettle();
    expect(shown(), [':apple:', ':mango:', ':Zebra:']);
    expect(EmojiPickerPrefs.customSort.value, EmoteSort.alphabetical);
  });
}

class _FakeClient extends Fake implements Client {
  @override
  final Map<String, BasicEvent> accountData = {};
}
