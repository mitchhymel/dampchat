import 'dart:typed_data';

import 'package:dampchat/media/attachment_sender.dart';
import 'package:dampchat/messages/drafts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    DraftStore.resetForTest();
  });

  test('keeps room and thread drafts apart and saves text', () async {
    final store = DraftStore.forUser('@me:x');
    await store.ready;
    store.save('!a:x', text: 'hello there');
    store.save(DraftStore.key('!a:x', r'$root'), text: 'in a thread');
    expect(store.forRoom('!a:x')?.text, 'hello there');
    expect(store[DraftStore.key('!a:x', r'$root')]?.text, 'in a thread');
    await store.flush();

    DraftStore.resetForTest();
    final again = DraftStore.forUser('@me:x');
    await again.ready;
    expect(again.forRoom('!a:x')?.text, 'hello there');
    expect(again[DraftStore.key('!a:x', r'$root')]?.text, 'in a thread');
  });

  test('empty text removes the draft', () async {
    final store = DraftStore.forUser('@me:x');
    await store.ready;
    store.save('!a:x', text: 'hi');
    store.save('!a:x', text: '  \n');
    expect(store.forRoom('!a:x'), isNull);
  });

  test('files stay in memory only', () async {
    final store = DraftStore.forUser('@me:x');
    await store.ready;
    final file = AttachmentSource.bytes('cat.png', Uint8List(3));
    store.save('!a:x', text: '', files: [file]);
    expect(store.forRoom('!a:x')?.preview, 'cat.png');
    await store.flush();

    DraftStore.resetForTest();
    final again = DraftStore.forUser('@me:x');
    await again.ready;
    expect(again.forRoom('!a:x'), isNull);
  });

  test('preview is one line', () {
    final d = Draft(text: 'line one\n\nline   two', time: DateTime(2026));
    expect(d.preview, 'line one line two');
  });
}
