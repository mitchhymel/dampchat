import 'package:dampchat/messages/message_list.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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

  Event message(String id, DateTime ts, {String? txn}) => Event(
    type: EventTypes.Message,
    senderId: '@a:localhost',
    eventId: id,
    originServerTs: ts,
    room: room,
    content: {'msgtype': 'm.text', 'body': 'hi'},
    unsigned: {'transaction_id': ?txn},
  );

  Future<double> heightAfterOneFrame(
    WidgetTester tester,
    Event e, {
    bool eligible = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            MessageArrival(
              key: ValueKey(e.eventId),
              event: e,
              eligible: eligible,
              child: const SizedBox(height: 100),
            ),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 40));
    return tester.getSize(find.byType(MessageArrival)).height;
  }

  testWidgets('a message that just arrived grows in', (tester) async {
    final h = await heightAfterOneFrame(
      tester,
      message(r'$new', DateTime.now()),
    );
    expect(h, greaterThan(0));
    expect(h, lessThan(100));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(MessageArrival)).height, 100);
  });

  testWidgets('older messages appear at once', (tester) async {
    final old = DateTime.now().subtract(const Duration(minutes: 5));
    expect(await heightAfterOneFrame(tester, message(r'$old', old)), 100);
  });

  testWidgets('rows further up never animate', (tester) async {
    final e = message(r'$up', DateTime.now());
    expect(await heightAfterOneFrame(tester, e, eligible: false), 100);
  });

  testWidgets('a sent message animates once, not again when the server '
      'copy replaces the local one', (tester) async {
    final now = DateTime.now();
    final local = message('txn1', now, txn: 'txn1');
    expect(await heightAfterOneFrame(tester, local), lessThan(100));
    await tester.pumpAndSettle();
    final remote = message(r'$real', now, txn: 'txn1');
    expect(await heightAfterOneFrame(tester, remote), 100);
  });
}
