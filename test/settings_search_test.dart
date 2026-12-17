import 'dart:io';

import 'package:dampchat/settings/settings_registry.dart';
import 'package:dampchat/settings/settings_search.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ids of the top results for [query], ignoring platform availability.
List<String> top(String query, [int n = 3]) {
  final all = [
    for (final e in settingEntries)
      SettingEntry(
        id: e.id,
        section: e.section,
        title: e.title,
        group: e.group,
        description: e.description,
        keywords: e.keywords,
      ),
  ];
  return searchSettings(
    query,
    entries: all,
    sectionTitles: const {
      'profile': 'Profile',
      'notifications': 'Notifications',
      'appearance': 'Appearance',
      'reactions': 'Reactions',
      'gestures': 'Gestures',
      'shortcuts': 'Keyboard shortcuts',
      'media': 'Media',
      'calls': 'Voice & video',
      'privacy': 'Privacy',
      'search': 'Search',
      'encryption': 'Encryption',
      'app-info': 'App info',
      'diagnostics': 'Diagnostics',
      'startup': 'Startup',
    },
  ).take(n).map((m) => m.entry.id).toList();
}

void main() {
  group('searchSettings', () {
    test('finds settings by synonyms', () {
      expect(top('dark').first, 'appearance.theme-mode');
      expect(top('dark mode').first, 'appearance.theme-mode');
      expect(top('night').first, 'appearance.theme-mode');
      expect(top('ding').first, 'notifications.sound');
      expect(top('wallpaper').first, 'appearance.chat-background');
      expect(top('seen').first, 'privacy.read-receipts');
      expect(top('password').first, SettingsAction.manageAccount);
      expect(top('logout').first, SettingsAction.signOut);
      expect(
        top('spotify', 2),
        containsAll(['media.music-previews', 'media.spotify-sign-in']),
      );
      expect(top('spotify login').first, 'media.spotify-sign-in');
      expect(top('emote size').first, 'reactions.emote-size-text');
      expect(top('reaction size').first, 'reactions.emote-size-reactions');
      expect(top('pfp').first, 'profile.picture');
      expect(top('avatar', 2), contains('profile.picture'));
      expect(top('display name').first, 'profile.display-name');
      expect(top('timezone').first, 'profile.time-zone');
      expect(top('mic test').first, 'calls.microphone');
      expect(top('tray').first, 'app-info.close-to-tray');
      expect(top('minimize to tray').first, 'app-info.close-to-tray');
      expect(top('webcam').first, 'calls.camera');
      expect(top('speakerphone').first, 'calls.speakerphone');
      expect(top('pip').first, 'calls.pip');
      expect(top('crash').first, 'diagnostics.last-crash');
      expect(top('logs', 3), contains('diagnostics.log'));
      expect(top('bug report').first, 'diagnostics.share');
      expect(top('verbose').first, 'diagnostics.verbose');
      expect(top('double click').first, 'gestures.double-tap');
      expect(top('triple tap').first, 'gestures.triple-tap');
      expect(top('swipe right').first, 'gestures.swipe-right');
      expect(top('swipe to reply', 2), contains('gestures.swipe-right'));
      expect(top('quick reaction').first, 'reactions.quick-bar');
      expect(top('quick reaction', 2), contains('gestures.double-tap'));
      expect(top('hover bar emoji').first, 'reactions.quick-bar');
      expect(top('bold shortcut').first, 'shortcuts.bold');
      expect(top('hotkey quick switcher').first, 'shortcuts.quickSwitcher');
      expect(top('reset shortcuts').first, 'shortcuts.reset-all');
      expect(
        top('storage', 2),
        containsAll(['search.storage', 'reactions.emote-storage']),
      );
      expect(
        top('disk space', 2),
        containsAll(['search.storage', 'reactions.emote-storage']),
      );
      expect(top('emoji cache').first, 'reactions.emote-storage');
      expect(top('download emoji').first, 'reactions.emote-prefetch');
      expect(top('search index').first, 'search.save-history');
    });

    test('font finds the font and the text size', () {
      expect(
        top('font', 2),
        containsAll(['appearance.font', 'appearance.text-size']),
      );
      expect(top('font size').first, 'appearance.text-size');
      expect(top('bigger text').first, 'appearance.text-size');
    });

    test('titles, prefixes, plurals and typos', () {
      expect(top('typing').first, 'privacy.typing');
      expect(top('autopl').first, 'media.autoplay-gifs');
      expect(top('sounds').first, 'notifications.sound');
      expect(top('notifcation sound').first, 'notifications.sound');
      expect(top('recieve').first, 'encryption.offline-device');
      expect(top('youtub').first, 'media.youtube-previews');
    });

    test('every word must match', () {
      expect(top('dark spotify'), isEmpty);
      expect(top('xyzzy'), isEmpty);
      expect(top('   '), isEmpty);
    });

    test('section names find their settings', () {
      final privacy = top('privacy', 10);
      expect(privacy, containsAll(['privacy.read-receipts', 'privacy.typing']));
    });

    test('unavailable settings are hidden', () {
      final hidden = SettingEntry(
        id: 'x',
        section: 'media',
        title: 'Hidden thing',
        available: () => false,
      );
      expect(searchSettings('hidden', entries: [hidden]), isEmpty);
    });
  });

  test('registry ids are unique and anchors exist in the code', () {
    final ids = settingEntries.map((e) => e.id).toList();
    expect(ids.toSet().length, ids.length, reason: 'duplicate ids');

    final source = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .map((f) => f.readAsStringSync())
        .join('\n');
    final anchors = RegExp(r"SettingAnchor\(\s*id: '([^']+)'")
        .allMatches(source)
        .map((m) => m.group(1)!)
        .toSet();
    const sections = {
      'profile',
      'notifications',
      'appearance',
      'startup',
      'reactions',
      'gestures',
      'shortcuts',
      'media',
      'calls',
      'privacy',
      'search',
      'encryption',
      'app-info',
      'diagnostics',
    };
    for (final e in settingEntries) {
      if (e.section.startsWith('action:')) continue;
      expect(sections, contains(e.section), reason: e.id);
      // Interpolated.
      if (e.id.startsWith('notifications.rule.')) continue;
      if (e.id.startsWith('shortcuts.') && e.id != 'shortcuts.reset-all') {
        continue;
      }
      expect(anchors, contains(e.id), reason: 'no SettingAnchor for ${e.id}');
    }
    for (final a in anchors) {
      if (a.contains(r'$')) continue;
      expect(
        ids,
        contains(a),
        reason: 'SettingAnchor $a has no registry entry',
      );
    }
  });
}
