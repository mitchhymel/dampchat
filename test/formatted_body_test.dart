// The in-memory prefs backend comes with shared_preferences.
// ignore_for_file: depend_on_referenced_packages

import 'package:dampchat/formatting/formatted_body.dart';
import 'package:dampchat/settings/emote_size_prefs.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Event _event(Room room, String body, [String? html]) => Event.fromJson({
  'type': 'm.room.message',
  'event_id': '\$e',
  'sender': '@bob:localhost',
  'origin_server_ts': 0,
  'content': {
    'msgtype': 'm.text',
    'body': body,
    if (html != null) ...{
      'format': 'org.matrix.custom.html',
      'formatted_body': html,
    },
  },
}, room);

Future<void> _pump(WidgetTester tester, Event event) => tester.pumpWidget(
  MaterialApp(
    theme: buildDampTheme(Brightness.dark),
    home: Scaffold(body: FormattedBody(event: event)),
  ),
);

/// Every TextSpan in the tree with its resolved style.
List<TextSpan> _spans(WidgetTester tester) {
  final out = <TextSpan>[];
  for (final rt in tester.widgetList<RichText>(find.byType(RichText))) {
    rt.text.visitChildren((s) {
      if (s is TextSpan && s.text != null) out.add(s);
      return true;
    });
  }
  return out;
}

void main() {
  late Room room;

  setUpAll(() async {
    sqfliteFfiInit();
    final client = Client(
      'test',
      database: await MatrixSdkDatabase.init(
        'test',
        database: await databaseFactoryFfi.openDatabase(':memory:'),
      ),
    );
    room = Room(id: '!r:localhost', client: client);
  });

  testWidgets('spoiler reveals on tap and hides on a second tap', (
    tester,
  ) async {
    await _pump(
      tester,
      _event(room, 'x', 'a <span data-mx-spoiler="">secret</span> b'),
    );
    TextSpan secret() => _spans(tester).firstWhere((s) => s.text == 'secret');
    final hiddenColor = secret().style!.color;
    expect(secret().style!.backgroundColor, hiddenColor);
    // Hidden block differs from the chat background.
    expect(hiddenColor, isNot(DampColors.dark.chat));
    expect(hiddenColor, isNot(DampColors.light.chat));
    (secret().recognizer as dynamic).onTap();
    await tester.pump();
    expect(secret().style!.color, isNot(hiddenColor));
    expect(secret().style!.backgroundColor, isNot(hiddenColor));
    expect(secret().recognizer, isNotNull);
    (secret().recognizer as dynamic).onTap();
    await tester.pump();
    expect(secret().style!.color, hiddenColor);
    expect(secret().style!.backgroundColor, hiddenColor);
  });

  testWidgets('bold, links and sanitizing', (tester) async {
    await _pump(
      tester,
      _event(
        room,
        'x',
        '<b>bold</b> <a href="https://x.org">link</a> '
            '<a href="javascript:alert(1)">evil</a><script>bad()</script>'
            '<mx-reply>quoted</mx-reply>',
      ),
    );
    final spans = _spans(tester);
    expect(
      spans.firstWhere((s) => s.text == 'bold').style!.fontWeight,
      FontWeight.w600,
    );
    expect(spans.firstWhere((s) => s.text == 'link').recognizer, isNotNull);
    expect(spans.firstWhere((s) => s.text == 'evil').recognizer, isNull);
    expect(spans.any((s) => s.text!.contains('bad')), isFalse);
    expect(spans.any((s) => s.text!.contains('quoted')), isFalse);
  });

  testWidgets('quote text matches the quote bar', (tester) async {
    await _pump(
      tester,
      _event(
        room,
        'x',
        '<blockquote><p>said <b>before</b> '
            '<a href="https://x.org">link</a> '
            '<font color="#ff0000">red</font></p></blockquote><p>reply</p>',
      ),
    );
    final bar = tester
        .widgetList<Container>(find.byType(Container))
        .map((w) => w.decoration)
        .whereType<BoxDecoration>()
        .map((d) => d.border)
        .whereType<Border>()
        .single
        .left
        .color;
    Color? colorOf(String text) =>
        _spans(tester).firstWhere((s) => s.text!.trim() == text).style!.color;
    expect(colorOf('said'), bar);
    expect(colorOf('before'), bar);
    expect(colorOf('link'), DampColors.dark.link);
    expect(colorOf('red'), const Color(0xFFFF0000));
    // The rest of the message keeps the normal text colour.
    expect(colorOf('reply'), isNot(bar));
  });

  testWidgets('tapping a mention pill opens that user', (tester) async {
    final opened = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDampTheme(Brightness.dark),
        home: Scaffold(
          body: MentionTap(
            onTap: (_, id) => opened.add(id),
            child: FormattedBody(
              event: _event(
                room,
                'hi Alice',
                'hi <a href="https://matrix.to/#/@alice:localhost">@Alice</a>',
              ),
            ),
          ),
        ),
      ),
    );
    final pill = _spans(tester).firstWhere((s) => s.text == '@Alice');
    expect(pill.mouseCursor, SystemMouseCursors.click);
    (pill.recognizer as dynamic).onTap();
    expect(opened, ['@alice:localhost']);
  });

  testWidgets('plain bodies linkify', (tester) async {
    await _pump(tester, _event(room, 'see https://dart.dev, ok'));
    final link = _spans(tester).firstWhere((s) => s.recognizer != null);
    expect(link.text, 'https://dart.dev');
  });

  testWidgets('system emoji in a message follow their size setting', (
    tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    await EmoteSizePrefs.setSyncWithCustom(false);
    await EmoteSizePrefs.setSystemText(null);
    await _pump(
      tester,
      _event(room, 'hi 😀 <b>yo 🎉</b>', 'hi 😀 <b>yo 🎉</b>'),
    );
    TextSpan span(String t) => _spans(tester).firstWhere((s) => s.text == t);
    // Matching the text size: the emoji stay inside the text runs.
    expect(_spans(tester).any((s) => s.text == '😀'), isFalse);

    await EmoteSizePrefs.setSystemText(47);
    await tester.pump();
    final size = EmoteSizePrefs.emojiFontSize(height: 47, textScale: 1);
    expect(span('😀').style!.fontSize, closeTo(size, 1e-9));
    expect(span('🎉').style!.fontSize, closeTo(size, 1e-9));
    // Bold stays bold around the bigger emoji.
    expect(span('🎉').style!.fontWeight, FontWeight.w600);
    expect(span('hi ').style!.fontSize, 15);
    await EmoteSizePrefs.setSystemText(null);
  });
}
