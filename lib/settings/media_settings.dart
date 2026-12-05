import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';

/// Account data holding how GIFs show in the timeline, so the choice
/// follows the user to their other devices.
/// Content: `{"inline_gifs": true, "autoplay_gifs": true,
/// "music_previews": true}`.
const mediaPrefsType = 'com.dampchat.media';

@immutable
class MediaPrefs {
  /// Show links to GIFs (a `.gif` URL, Giphy, Tenor) as the GIF itself
  /// under the message, instead of only the link.
  final bool inlineGifs;

  /// GIFs start playing (on repeat) as soon as they're on screen. When off
  /// they show their first frame until tapped.
  final bool autoplayGifs;

  /// Show a card with the song, artist, album and a playable preview
  /// under Spotify, Apple Music and YouTube Music links.
  final bool musicPreviews;

  const MediaPrefs({
    this.inlineGifs = true,
    this.autoplayGifs = true,
    this.musicPreviews = true,
  });

  static MediaPrefs of(Client client) {
    final content = client.accountData[mediaPrefsType]?.content;
    if (content == null) return const MediaPrefs();
    return MediaPrefs(
      inlineGifs: content.tryGet<bool>('inline_gifs') ?? true,
      autoplayGifs: content.tryGet<bool>('autoplay_gifs') ?? true,
      musicPreviews: content.tryGet<bool>('music_previews') ?? true,
    );
  }

  static final _notifiers = Expando<ValueNotifier<MediaPrefs>>();

  /// The user's current choice, updated when it changes here or on another
  /// device. Widgets showing GIFs listen to it so a change applies to
  /// what's already on screen.
  static ValueListenable<MediaPrefs> listenable(Client client) {
    var n = _notifiers[client];
    if (n == null) {
      final created = n = ValueNotifier(of(client));
      _notifiers[client] = created;
      client.onSync.stream
          .where(
            (s) => s.accountData?.any((e) => e.type == mediaPrefsType) ?? false,
          )
          .listen((_) => created.value = of(client));
    }
    return n;
  }

  MediaPrefs copyWith({
    bool? inlineGifs,
    bool? autoplayGifs,
    bool? musicPreviews,
  }) => MediaPrefs(
    inlineGifs: inlineGifs ?? this.inlineGifs,
    autoplayGifs: autoplayGifs ?? this.autoplayGifs,
    musicPreviews: musicPreviews ?? this.musicPreviews,
  );

  Future<void> save(Client client) async {
    // Takes effect straight away, before the server echoes it back.
    final n = listenable(client) as ValueNotifier<MediaPrefs>;
    final before = n.value;
    n.value = this;
    try {
      await client.setAccountData(client.userID!, mediaPrefsType, {
        'inline_gifs': inlineGifs,
        'autoplay_gifs': autoplayGifs,
        'music_previews': musicPreviews,
      });
    } catch (_) {
      n.value = before;
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is MediaPrefs &&
      other.inlineGifs == inlineGifs &&
      other.autoplayGifs == autoplayGifs &&
      other.musicPreviews == musicPreviews;

  @override
  int get hashCode => Object.hash(inlineGifs, autoplayGifs, musicPreviews);
}

/// Settings › Media: how GIFs and music links show in the timeline. Saved in account data,
/// so it's the same on every device.
class MediaSettings extends StatelessWidget {
  final Client client;

  const MediaSettings({required this.client, super.key});

  Future<void> _save(BuildContext context, MediaPrefs p) async {
    try {
      await p.save(client);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text("Couldn't save: $e")));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(backgroundColor: c.sidebar, title: const Text('Media')),
      body: ValueListenableBuilder<MediaPrefs>(
        valueListenable: MediaPrefs.listenable(client),
        builder: (context, p, _) => ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            SwitchListTile(
              value: p.inlineGifs,
              onChanged: (v) => _save(context, p.copyWith(inlineGifs: v)),
              title: const Text('Show GIF links as GIFs'),
              subtitle: const Text(
                'When someone sends a link to a GIF (a .gif address, Giphy '
                'or Tenor), show the GIF in the chat. When off, it stays a '
                'link.',
              ),
            ),
            SwitchListTile(
              value: p.autoplayGifs,
              onChanged: (v) => _save(context, p.copyWith(autoplayGifs: v)),
              title: const Text('Autoplay GIFs'),
              subtitle: const Text(
                'Play GIFs on repeat as soon as they appear. When off, tap a '
                'GIF to play it. Either way, tapping a GIF plays or pauses '
                'it.',
              ),
            ),
            SwitchListTile(
              value: p.musicPreviews,
              onChanged: (v) => _save(context, p.copyWith(musicPreviews: v)),
              title: const Text('Music link previews'),
              subtitle: const Text(
                'Under Spotify, Apple Music and YouTube Music links, show the '
                'song, artist and album, with a short preview you can play. '
                'When off, they stay links.',
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                'Showing a linked GIF or music preview loads it from the site '
                'it links to (Spotify, Apple, YouTube...), which can see your '
                'IP address and which link was shared, like opening the link '
                'would. Messages stay encrypted either way.',
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
