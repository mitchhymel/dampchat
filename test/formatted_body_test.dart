import 'package:dampchat/formatting/formatted_body.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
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

  testWidgets('plain bodies linkify', (tester) async {
    await _pump(tester, _event(room, 'see https://dart.dev, ok'));
    final link = _spans(tester).firstWhere((s) => s.recognizer != null);
    expect(link.text, 'https://dart.dev');
  });
}
