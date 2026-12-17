import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:url_launcher/url_launcher.dart';

import '../desktop/background_pause.dart';
import '../media/gif_search.dart';
import '../media/spotify_account.dart';
import '../theme/dampchat_theme.dart';
import 'gif_provider_prefs.dart';
import 'setting_anchor.dart';

/// Account data holding how GIFs show in the timeline, so the choice
/// follows the user to their other devices.
/// Content: `{"inline_gifs": true, "autoplay_gifs": true,
/// "music_previews": true, "youtube_previews": true,
/// "tweet_previews": true, "reddit_previews": true,
/// "instagram_previews": true, "instagram_captions": false,
/// "link_previews": true, "link_previews_encrypted": true,
/// "animate_emotes": true, "autoplay_embeds": false}`.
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

  /// Show Instagram post and reel links as Instagram's own embed, in a
  /// webview.
  final bool instagramPreviews;

  /// Include the post's caption in Instagram embeds (makes them taller).
  final bool instagramCaptions;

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

  /// Videos in link previews (Reddit, X and Instagram posts, YouTube
  /// cards) start playing, muted, as soon as they show. Off by default:
  /// then they wait for a tap.
  final bool autoplayEmbeds;

  const MediaPrefs({
    this.inlineGifs = true,
    this.autoplayGifs = true,
    this.musicPreviews = true,
    this.youtubePreviews = true,
    this.tweetPreviews = true,
    this.redditPreviews = true,
    this.instagramPreviews = true,
    this.instagramCaptions = false,
    this.linkPreviews = true,
    this.linkPreviewsEncrypted = true,
    this.animateEmotes = true,
    this.autoplayEmbeds = false,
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
      instagramPreviews: content.tryGet<bool>('instagram_previews') ?? true,
      instagramCaptions: content.tryGet<bool>('instagram_captions') ?? false,
      linkPreviews: content.tryGet<bool>('link_previews') ?? true,
      linkPreviewsEncrypted:
          content.tryGet<bool>('link_previews_encrypted') ?? true,
      animateEmotes: content.tryGet<bool>('animate_emotes') ?? true,
      autoplayEmbeds: content.tryGet<bool>('autoplay_embeds') ?? false,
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
    bool? instagramPreviews,
    bool? instagramCaptions,
    bool? linkPreviews,
    bool? linkPreviewsEncrypted,
    bool? animateEmotes,
    bool? autoplayEmbeds,
  }) => MediaPrefs(
    inlineGifs: inlineGifs ?? this.inlineGifs,
    autoplayGifs: autoplayGifs ?? this.autoplayGifs,
    musicPreviews: musicPreviews ?? this.musicPreviews,
    youtubePreviews: youtubePreviews ?? this.youtubePreviews,
    tweetPreviews: tweetPreviews ?? this.tweetPreviews,
    redditPreviews: redditPreviews ?? this.redditPreviews,
    instagramPreviews: instagramPreviews ?? this.instagramPreviews,
    instagramCaptions: instagramCaptions ?? this.instagramCaptions,
    linkPreviews: linkPreviews ?? this.linkPreviews,
    linkPreviewsEncrypted: linkPreviewsEncrypted ?? this.linkPreviewsEncrypted,
    animateEmotes: animateEmotes ?? this.animateEmotes,
    autoplayEmbeds: autoplayEmbeds ?? this.autoplayEmbeds,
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
        'instagram_previews': instagramPreviews,
        'instagram_captions': instagramCaptions,
        'link_previews': linkPreviews,
        'link_previews_encrypted': linkPreviewsEncrypted,
        'animate_emotes': animateEmotes,
        'autoplay_embeds': autoplayEmbeds,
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
      other.instagramPreviews == instagramPreviews &&
      other.instagramCaptions == instagramCaptions &&
      other.linkPreviews == linkPreviews &&
      other.linkPreviewsEncrypted == linkPreviewsEncrypted &&
      other.animateEmotes == animateEmotes &&
      other.autoplayEmbeds == autoplayEmbeds;

  @override
  int get hashCode => Object.hash(
    inlineGifs,
    autoplayGifs,
    musicPreviews,
    youtubePreviews,
    tweetPreviews,
    redditPreviews,
    instagramPreviews,
    instagramCaptions,
    linkPreviews,
    linkPreviewsEncrypted,
    animateEmotes,
    autoplayEmbeds,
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
            const GifProviderSettings(),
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
            if (BackgroundPause.supported)
              SettingAnchor(
                id: 'media.pause-in-background',
                child: ValueListenableBuilder<bool>(
                  valueListenable: BackgroundPause.enabled,
                  builder: (context, on, _) => SwitchListTile(
                    value: on,
                    onChanged: BackgroundPause.setEnabled,
                    title: const Text('Pause animations in the background'),
                    subtitle: const Text(
                      "While dampchat isn't the active window, GIFs, "
                      'animated emoji and other looping animations stop, so '
                      'it leaves the graphics card alone. New messages still '
                      'show up. Some graphics drivers '
                      '(seen with NVIDIA on Windows) can crash an app that '
                      'keeps drawing in the background.',
                    ),
                  ),
                ),
              ),
            if (GifPlayback.supported)
              const SettingAnchor(
                id: 'media.gif-playback',
                child: GifPlaybackSlider(),
              ),
            // On Windows the GIF playback slider covers this.
            if (!GifPlayback.supported)
              SettingAnchor(
                id: 'media.pause-while-scrolling',
                child: ValueListenableBuilder<bool>(
                  valueListenable: ScrollPause.enabled,
                  builder: (context, on, _) => SwitchListTile(
                    value: on,
                    onChanged: ScrollPause.setEnabled,
                    title: const Text('Pause GIFs while scrolling'),
                    subtitle: const Text(
                      'While you scroll through messages, GIFs and animated '
                      'emoji hold still and carry on when you stop. Some '
                      'graphics drivers (seen with NVIDIA on Windows) can crash '
                      'an app that scrolls many moving pictures at once.',
                    ),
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
                  'Under Spotify, Apple Music and YouTube Music links, show '
                  "the service's own player, or the song, artist and album "
                  "with a short preview you can play where it can't load. "
                  'When off, they stay links.',
                ),
              ),
            ),
            if (SpotifyAccount.isAvailable)
              const SettingAnchor(
                id: 'media.spotify-sign-in',
                child: _SpotifySignInTile(),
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
              id: 'media.instagram-previews',
              child: SwitchListTile(
                value: p.instagramPreviews,
                onChanged: (v) =>
                    _save(context, p.copyWith(instagramPreviews: v)),
                title: const Text('Instagram post previews'),
                subtitle: const Text(
                  'Under Instagram post and reel links, show the post the way '
                  'Instagram shows it on other websites, with reels playable '
                  'in the chat. If it can\'t load, you get a website preview '
                  'instead.',
                ),
              ),
            ),
            SettingAnchor(
              id: 'media.instagram-captions',
              child: SwitchListTile(
                value: p.instagramCaptions,
                onChanged: p.instagramPreviews
                    ? (v) => _save(context, p.copyWith(instagramCaptions: v))
                    : null,
                title: const Text('Show Instagram captions'),
                subtitle: const Text(
                  'Include the post\'s caption under the picture or video. '
                  'Long captions make the preview much taller.',
                ),
              ),
            ),
            SettingAnchor(
              id: 'media.autoplay-embeds',
              child: SwitchListTile(
                value: p.autoplayEmbeds,
                onChanged: (v) => _save(context, p.copyWith(autoplayEmbeds: v)),
                title: const Text('Autoplay videos in link previews'),
                subtitle: const Text(
                  'Videos in Reddit, X and Instagram post previews and YouTube '
                  'cards start playing, muted, as soon as they appear. Tap '
                  'the video to turn the sound on. When off, they wait for '
                  'you to press play.',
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

/// Settings › Media › GIF playback (Windows): a slider from "only when I
/// point at them" to "always play" for GIFs and animated emoji in the
/// timeline and room list. Per device.
class GifPlaybackSlider extends StatelessWidget {
  const GifPlaybackSlider({super.key});

  static String describe(GifPlaybackLevel level) => switch (level) {
    GifPlaybackLevel.hoverOnly =>
      'Nothing moves by itself. GIFs, animated emoji (in reactions, '
          'messages and the room list), stickers and avatars play while '
          'the mouse is over them. Click a GIF to keep it playing.',
    GifPlaybackLevel.emojiOnly =>
      'Animated emoji play in reactions, messages and the room list. GIFs, '
          'stickers and avatars play while the mouse is over them, or click '
          'a GIF to keep it playing.',
    GifPlaybackLevel.oneGif =>
      'Animated emoji play. Only one GIF plays at a time: the newest on '
          'screen, or the one under the mouse or that you clicked. Stickers '
          'and avatars play while the mouse is over them.',
    GifPlaybackLevel.pauseWhileScrolling =>
      'GIFs and animated emoji play, and hold still while you scroll '
          'through messages.',
    GifPlaybackLevel.always =>
      'GIFs and animated emoji play all the time, even while scrolling.',
  };

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return ValueListenableBuilder<GifPlaybackLevel>(
      valueListenable: GifPlayback.level,
      builder: (context, level, _) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('GIF playback', style: TextStyle(color: c.text, fontSize: 16)),
            const SizedBox(height: 2),
            Text(
              'How much moves on screen. Some graphics drivers (seen with '
              'NVIDIA on Windows) can crash dampchat while GIFs play, so '
              'slide left if it keeps crashing. Saved on this device only.',
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
            Slider(
              value: level.index.toDouble(),
              min: 0,
              max: (GifPlaybackLevel.values.length - 1).toDouble(),
              divisions: GifPlaybackLevel.values.length - 1,
              label: level.label,
              semanticFormatterCallback: (v) =>
                  GifPlaybackLevel.values[v.round()].label,
              onChanged: (v) =>
                  GifPlayback.setLevel(GifPlaybackLevel.values[v.round()]),
            ),
            Row(
              children: [
                Text('Fewer', style: TextStyle(color: c.muted, fontSize: 12)),
                const Spacer(),
                Text('More', style: TextStyle(color: c.muted, fontSize: 12)),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              level.label,
              style: TextStyle(
                color: c.text,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              describe(level),
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

/// Settings › Media › GIF search: which service the GIF picker uses, and the
/// user's own GIPHY API key. Per device (the key never leaves it).
class GifProviderSettings extends StatefulWidget {
  const GifProviderSettings({super.key});

  @override
  State<GifProviderSettings> createState() => _GifProviderSettingsState();
}

class _GifProviderSettingsState extends State<GifProviderSettings> {
  final _prefs = GifProviderPrefs.instance;
  late final _loaded = _prefs.ensureLoaded();

  void _error(String what, Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text("Couldn't $what (${e.runtimeType})")),
    );
  }

  Future<void> _editKey() async {
    final key = await showDialog<String>(
      context: context,
      builder: (context) => const _GiphyKeyDialog(),
    );
    if (key == null || key.trim().isEmpty) return;
    try {
      await _prefs.setGiphyKey(key);
      if (_prefs.provider.value != GifProviderId.giphy) {
        await _prefs.setProvider(GifProviderId.giphy);
      }
    } catch (e) {
      _error('save the key', e);
    }
  }

  Future<void> _removeKey() async {
    try {
      await _prefs.setGiphyKey('');
    } catch (e) {
      _error('remove the key', e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return FutureBuilder<void>(
      future: _loaded,
      builder: (context, snap) => ListenableBuilder(
        listenable: Listenable.merge([
          _prefs.provider,
          _prefs.giphyKey,
          _prefs.playAllInPicker,
        ]),
        builder: (context, _) {
          final provider = _prefs.provider.value;
          final hasKey = _prefs.giphyKey.value.isNotEmpty;
          final klipyBuilt = KlipyClient().configured;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingAnchor(
                id: 'media.gif-provider',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Text(
                        'GIF search',
                        style: TextStyle(color: c.text, fontSize: 16),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
                      child: Text(
                        'Which service the GIF button searches. Saved on '
                        'this device only.',
                        style: TextStyle(color: c.muted, fontSize: 13),
                      ),
                    ),
                    RadioGroup<GifProviderId>(
                      groupValue: provider,
                      onChanged: (v) {
                        if (v != null) _prefs.setProvider(v);
                      },
                      child: Column(
                        children: [
                          RadioListTile<GifProviderId>(
                            value: GifProviderId.klipy,
                            title: const Text('KLIPY'),
                            subtitle: Text(
                              klipyBuilt
                                  ? 'Built in, nothing to set up.'
                                  : 'This build has no KLIPY key, so search '
                                        "won't work.",
                            ),
                          ),
                          RadioListTile<GifProviderId>(
                            value: GifProviderId.giphy,
                            title: const Text('GIPHY'),
                            subtitle: Text(
                              hasKey
                                  ? 'Uses your API key.'
                                  : 'Needs your own API key (below).',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (gifPickerRiskyPlatform)
                SettingAnchor(
                  id: 'media.gif-picker-play-all',
                  child: SwitchListTile(
                    secondary: const Icon(Icons.gif_box_outlined),
                    title: const Text('Play all GIFs in the picker'),
                    subtitle: const Text(
                      'Off: the picker shows still previews and plays the '
                      'GIF under the mouse. Playing them all at once can '
                      'crash dampchat on some graphics cards (seen with '
                      'NVIDIA drivers).',
                    ),
                    value: _prefs.playAllInPicker.value,
                    onChanged: (on) async {
                      try {
                        await _prefs.setPlayAllInPicker(on);
                      } catch (e) {
                        _error('save the setting', e);
                      }
                    },
                  ),
                ),
              SettingAnchor(
                id: 'media.giphy-key',
                child: ListTile(
                  leading: const Icon(Icons.key_outlined),
                  title: const Text('GIPHY API key'),
                  subtitle: Text(
                    hasKey
                        ? 'Saved securely on this device.'
                        : 'Create a free app on the GIPHY developer '
                              'dashboard and paste its API key. Free (beta) '
                              'keys allow 100 searches an hour.',
                  ),
                  trailing: Wrap(
                    spacing: 4,
                    children: [
                      if (hasKey)
                        TextButton(
                          onPressed: _removeKey,
                          child: const Text('Remove'),
                        ),
                      FilledButton.tonal(
                        onPressed: _editKey,
                        child: Text(hasKey ? 'Change' : 'Add key'),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 16, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: const Text('Open the GIPHY developer dashboard'),
                    onPressed: () => launchUrl(
                      GiphyClient.dashboard,
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Asks for the GIPHY key, hidden like a password.
class _GiphyKeyDialog extends StatefulWidget {
  const _GiphyKeyDialog();

  @override
  State<_GiphyKeyDialog> createState() => _GiphyKeyDialogState();
}

class _GiphyKeyDialogState extends State<_GiphyKeyDialog> {
  final _field = TextEditingController();
  bool _show = false;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('GIPHY API key'),
    content: TextField(
      controller: _field,
      autofocus: true,
      obscureText: !_show,
      autocorrect: false,
      enableSuggestions: false,
      onSubmitted: (v) => Navigator.pop(context, v),
      decoration: InputDecoration(
        hintText: 'Paste your key',
        suffixIcon: IconButton(
          tooltip: _show ? 'Hide' : 'Show',
          icon: Icon(_show ? Icons.visibility_off : Icons.visibility),
          onPressed: () => setState(() => _show = !_show),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _field.text),
        child: const Text('Save'),
      ),
    ],
  );
}

/// Settings › Media: sign in to Spotify in the app, so Spotify players play
/// whole songs.
class _SpotifySignInTile extends StatefulWidget {
  const _SpotifySignInTile();

  @override
  State<_SpotifySignInTile> createState() => _SpotifySignInTileState();
}

class _SpotifySignInTileState extends State<_SpotifySignInTile> {
  @override
  void initState() {
    super.initState();
    SpotifyAccount.load();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: SpotifyAccount.signedIn,
    builder: (context, signedIn, _) => ListTile(
      leading: const Icon(Icons.music_note_outlined),
      title: const Text('Spotify account'),
      subtitle: Text(
        signedIn
            ? 'Signed in on this device. Spotify players play whole songs '
                  'where this device can (otherwise 30 second previews).'
            : 'Sign in so Spotify players play whole songs instead of 30 '
                  'second previews, where this device supports it. Your '
                  'password goes only to Spotify.',
      ),
      trailing: signedIn
          ? TextButton(
              onPressed: () async {
                await SpotifyAccount.signOut();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Signed out of Spotify')),
                );
              },
              child: const Text('Sign out'),
            )
          : FilledButton.tonal(
              onPressed: () => SpotifyAccount.signIn(context),
              child: const Text('Sign in'),
            ),
    ),
  );
}
