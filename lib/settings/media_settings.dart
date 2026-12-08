import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';
import 'setting_anchor.dart';

/// Account data holding how GIFs show in the timeline, so the choice
/// follows the user to their other devices.
/// Content: `{"inline_gifs": true, "autoplay_gifs": true,
/// "music_previews": true, "youtube_previews": true,
/// "tweet_previews": true, "reddit_previews": true, "link_previews": true, "link_previews_encrypted": true,
/// "animate_emotes": true}`.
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

  /// Show a card with the thumbnail, title and channel under YouTube
  /// links, which plays the video in the chat.
  final bool youtubePreviews;

  /// Show X (Twitter) post links as X's own embedded post, in a webview.
  final bool tweetPreviews;

  /// Show Reddit post and comment links as Reddit's own embed, in a
  /// webview.
  final bool redditPreviews;

  /// Show a card with the site, title, description and picture under
  /// other website links, fetched by the homeserver.
  final bool linkPreviews;

  /// Also show those cards in encrypted rooms. Fetching a preview tells
  /// the homeserver which link was shared, which it otherwise can't read.
  final bool linkPreviewsEncrypted;

  /// Animated custom emoji (GIF image pack images) play wherever they
  /// show: in messages, reaction chips and the emoji picker. When off they
  /// show their first frame.
  final bool animateEmotes;

  const MediaPrefs({
    this.inlineGifs = true,
    this.autoplayGifs = true,
    this.musicPreviews = true,
    this.youtubePreviews = true,
    this.tweetPreviews = true,
    this.redditPreviews = true,
    this.linkPreviews = true,
    this.linkPreviewsEncrypted = true,
    this.animateEmotes = true,
  });

  static MediaPrefs of(Client client) {
    final content = client.accountData[mediaPrefsType]?.content;
    if (content == null) return const MediaPrefs();
    return MediaPrefs(
      inlineGifs: content.tryGet<bool>('inline_gifs') ?? true,
      autoplayGifs: content.tryGet<bool>('autoplay_gifs') ?? true,
      musicPreviews: content.tryGet<bool>('music_previews') ?? true,
      youtubePreviews: content.tryGet<bool>('youtube_previews') ?? true,
      tweetPreviews: content.tryGet<bool>('tweet_previews') ?? true,
      redditPreviews: content.tryGet<bool>('reddit_previews') ?? true,
      linkPreviews: content.tryGet<bool>('link_previews') ?? true,
      linkPreviewsEncrypted:
          content.tryGet<bool>('link_previews_encrypted') ?? true,
      animateEmotes: content.tryGet<bool>('animate_emotes') ?? true,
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
    bool? youtubePreviews,
    bool? tweetPreviews,
    bool? redditPreviews,
    bool? linkPreviews,
    bool? linkPreviewsEncrypted,
    bool? animateEmotes,
  }) => MediaPrefs(
    inlineGifs: inlineGifs ?? this.inlineGifs,
    autoplayGifs: autoplayGifs ?? this.autoplayGifs,
    musicPreviews: musicPreviews ?? this.musicPreviews,
    youtubePreviews: youtubePreviews ?? this.youtubePreviews,
    tweetPreviews: tweetPreviews ?? this.tweetPreviews,
    redditPreviews: redditPreviews ?? this.redditPreviews,
    linkPreviews: linkPreviews ?? this.linkPreviews,
    linkPreviewsEncrypted: linkPreviewsEncrypted ?? this.linkPreviewsEncrypted,
    animateEmotes: animateEmotes ?? this.animateEmotes,
  );

  /// Whether website link cards show in [room].
  bool linkPreviewsIn(Room room) =>
      linkPreviews && (linkPreviewsEncrypted || !room.encrypted);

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
        'youtube_previews': youtubePreviews,
        'tweet_previews': tweetPreviews,
        'reddit_previews': redditPreviews,
        'link_previews': linkPreviews,
        'link_previews_encrypted': linkPreviewsEncrypted,
        'animate_emotes': animateEmotes,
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
      other.musicPreviews == musicPreviews &&
      other.youtubePreviews == youtubePreviews &&
      other.tweetPreviews == tweetPreviews &&
      other.redditPreviews == redditPreviews &&
      other.linkPreviews == linkPreviews &&
      other.linkPreviewsEncrypted == linkPreviewsEncrypted &&
      other.animateEmotes == animateEmotes;

  @override
  int get hashCode => Object.hash(
    inlineGifs,
    autoplayGifs,
    musicPreviews,
    youtubePreviews,
    tweetPreviews,
    redditPreviews,
    linkPreviews,
    linkPreviewsEncrypted,
    animateEmotes,
  );
}

/// Settings › Media: how GIFs, music, YouTube and website links show in the
/// timeline. Saved in account data, so it's the same on every device.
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
            SettingAnchor(
              id: 'media.inline-gifs',
              child: SwitchListTile(
                value: p.inlineGifs,
                onChanged: (v) => _save(context, p.copyWith(inlineGifs: v)),
                title: const Text('Show GIF links as GIFs'),
                subtitle: const Text(
                  'When someone sends a link to a GIF (a .gif address, Giphy '
                  'or Tenor), show the GIF in the chat. When off, it stays a '
                  'link.',
                ),
              ),
            ),
            SettingAnchor(
              id: 'media.autoplay-gifs',
              child: SwitchListTile(
                value: p.autoplayGifs,
                onChanged: (v) => _save(context, p.copyWith(autoplayGifs: v)),
                title: const Text('Autoplay GIFs'),
                subtitle: const Text(
                  'Play GIFs on repeat as soon as they appear. When off, tap a '
                  'GIF to play it. Either way, tapping a GIF plays or pauses '
                  'it.',
                ),
              ),
            ),
            SettingAnchor(
              id: 'media.animate-emotes',
              child: SwitchListTile(
                value: p.animateEmotes,
                onChanged: (v) => _save(context, p.copyWith(animateEmotes: v)),
                title: const Text('Play animated emoji'),
                subtitle: const Text(
                  'Custom emoji uploaded as GIFs play on repeat in messages, '
                  'reactions and the emoji picker. When off, they show their '
                  'first frame.',
                ),
              ),
            ),
            SettingAnchor(
              id: 'media.music-previews',
              child: SwitchListTile(
                value: p.musicPreviews,
                onChanged: (v) => _save(context, p.copyWith(musicPreviews: v)),
                title: const Text('Music link previews'),
                subtitle: const Text(
                  'Under Spotify, Apple Music and YouTube Music links, show the '
                  'song, artist and album, with a short preview you can play. '
                  'When off, they stay links.',
                ),
              ),
            ),
            SettingAnchor(
              id: 'media.youtube-previews',
              child: SwitchListTile(
                value: p.youtubePreviews,
                onChanged: (v) =>
                    _save(context, p.copyWith(youtubePreviews: v)),
                title: const Text('YouTube video previews'),
                subtitle: const Text(
                  'Under YouTube links, show the video\'s thumbnail, title and '
                  'channel, and play it right in the chat or filling the '
                  'window. When off, they stay links.',
                ),
              ),
            ),
            SettingAnchor(
              id: 'media.tweet-previews',
              child: SwitchListTile(
                value: p.tweetPreviews,
                onChanged: (v) => _save(context, p.copyWith(tweetPreviews: v)),
                title: const Text('X (Twitter) post previews'),
                subtitle: const Text(
                  'Under x.com and twitter.com post links, show the post the '
                  'way X shows it on other websites. If it can\'t load, you '
                  'get a website preview instead.',
                ),
              ),
            ),
            SettingAnchor(
              id: 'media.reddit-previews',
              child: SwitchListTile(
                value: p.redditPreviews,
                onChanged: (v) => _save(context, p.copyWith(redditPreviews: v)),
                title: const Text('Reddit post previews'),
                subtitle: const Text(
                  'Under Reddit post and comment links, show the post the way '
                  'Reddit shows it on other websites. If it can\'t load, you '
                  'get a website preview instead.',
                ),
              ),
            ),
            SettingAnchor(
              id: 'media.link-previews',
              child: SwitchListTile(
                value: p.linkPreviews,
                onChanged: (v) => _save(context, p.copyWith(linkPreviews: v)),
                title: const Text('Website link previews'),
                subtitle: const Text(
                  'Under links to other websites, show the site, page title, '
                  'description and picture. Your homeserver fetches them, so '
                  'the website never sees your IP address. When off, they '
                  'stay links.',
                ),
              ),
            ),
            SettingAnchor(
              id: 'media.link-previews-encrypted',
              child: SwitchListTile(
                value: p.linkPreviewsEncrypted,
                onChanged: p.linkPreviews
                    ? (v) =>
                          _save(context, p.copyWith(linkPreviewsEncrypted: v))
                    : null,
                title: const Text('Website previews in encrypted rooms'),
                subtitle: const Text(
                  'To make a preview, your homeserver has to be told the link. '
                  'In encrypted rooms it otherwise can\'t read what you share, '
                  'so turn this off to keep links there private from it too.',
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                'Showing a linked GIF, music or video preview loads it from '
                'the site it links to (Spotify, Apple, YouTube...), which can '
                'see your IP address and which link was shared, like opening '
                'the link would. X and Reddit posts load from X and Reddit. '
                'YouTube videos play from youtube-nocookie.com, '
                'which sets no cookies until you press play. Messages stay '
                'encrypted either way.',
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
