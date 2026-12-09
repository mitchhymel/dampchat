import 'dart:io';

import 'package:dampchat/calls/room_call.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every call reaction has a bundled sound', () {
    for (final emoji in reactionNames.keys) {
      final name = reactionSoundFor(emoji);
      expect(
        File('assets/sounds/call/$name.mp3').existsSync(),
        isTrue,
        reason: '$emoji -> $name',
      );
    }
    expect(File('assets/sounds/call/raise_hand.mp3').existsSync(), isTrue);
  });

  test('reactions match Element Call sounds', () {
    expect(reactionSoundFor('🐶'), 'dog');
    expect(reactionSoundFor('👏'), 'clap');
    expect(reactionSoundFor('🥁'), 'baduntss');
    expect(reactionSoundFor('👍'), 'generic');
  });
}
