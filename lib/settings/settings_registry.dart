import 'package:flutter/foundation.dart';

import '../media/spotify_account.dart';
import '../notifications/notification_service.dart';
import '../notifications/push_rule_categories.dart';
import '../notifications/taskbar_badge.dart';
import '../updates/app_updater.dart';
import '../updates/linux_desktop_entry.dart';

/// One thing Settings search can find.
///
/// To make a new setting searchable: add an entry here, and wrap the setting's
/// widget in a `SettingAnchor` with the same id so search can scroll
/// to it and flash it. test/settings_search_test.dart fails if the two drift
/// apart. Put words people might type in [keywords]: synonyms, the names
/// other apps use, and what the setting is *for* ("ding" for sound).
class SettingEntry {
  /// Unique; also the [SettingAnchor] id.
  final String id;

  /// The `settingsSections` id it lives in, or one of the [SettingsAction]
  /// ids for links at the bottom of the sidebar.
  final String section;

  final String title;

  /// The heading it sits under inside its section, if any.
  final String? group;

  final String description;
  final List<String> keywords;

  /// False hides it from results, for settings only some platforms show.
  final bool Function()? available;

  const SettingEntry({
    required this.id,
    required this.section,
    required this.title,
    this.group,
    this.description = '',
    this.keywords = const [],
    this.available,
  });

  bool get isAvailable => available?.call() ?? true;
}

/// Sidebar items that aren't sections: search results for them do what the
/// sidebar item does.
abstract final class SettingsAction {
  static const shortcuts = 'action:shortcuts';
  static const manageAccount = 'action:manage-account';
  static const signOut = 'action:sign-out';
}

bool get _touchFirst =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

/// Extra words for the account notification rules, by category id.
const _categoryKeywords = <String, List<String>>{
  'dm': ['dm', 'direct', 'private', 'one on one', '1:1', 'pm', 'whisper'],
  'group': ['rooms', 'channels', 'group chat', 'messages'],
  'notices': ['bots', 'integrations', 'notices', 'automated'],
  'user_mention': ['mention', 'ping', 'tag', 'name', 'at', 'highlight'],
  'room_mention': ['@room', '@everyone', 'everyone', 'all', 'ping', 'here'],
  'invite': ['invitation', 'invited', 'join'],
  'call': ['ring', 'ringing', 'voice', 'video', 'phone', 'incoming'],
  'poll': ['vote', 'survey'],
  'reaction': ['emoji', 'react', 'likes'],
  'member': ['join', 'leave', 'left', 'joined', 'rename', 'membership'],
  'tombstone': ['upgrade', 'replaced', 'version'],
  'server_notice': ['admin', 'administrator', 'homeserver', 'system'],
};

/// Every searchable setting, in the order Settings shows them.
final List<SettingEntry> settingEntries = [
  // ── Profile ──
  const SettingEntry(
    id: 'profile.picture',
    section: 'profile',
    title: 'Profile picture',
    description: 'The avatar others see next to your messages',
    keywords: ['avatar', 'photo', 'picture', 'image', 'pfp', 'icon', 'me'],
  ),
  const SettingEntry(
    id: 'profile.display-name',
    section: 'profile',
    title: 'Display name',
    description: 'Your name in every room',
    keywords: ['name', 'nickname', 'nick', 'username', 'rename', 'me'],
  ),
  const SettingEntry(
    id: 'profile.time-zone',
    section: 'profile',
    title: 'Time zone',
    description: 'Let others see your local time',
    keywords: ['timezone', 'tz', 'local time', 'clock', 'location'],
  ),
  const SettingEntry(
    id: 'profile.fields',
    section: 'profile',
    title: 'Profile fields',
    description: 'Custom public fields on your profile, like pronouns',
    keywords: ['pronouns', 'bio', 'about', 'custom', 'extended'],
  ),

  // ── Notifications ──
  SettingEntry(
    id: 'notifications.show-on-device',
    section: 'notifications',
    group: 'This device',
    title: 'Show notifications on this device',
    description: 'Only affects this device',
    keywords: [
      'enable',
      'disable',
      'turn off',
      'mute',
      'silence',
      'alerts',
      'popups',
      'toast',
      'banner',
      'do not disturb',
      'dnd',
      'quiet',
    ],
  ),
  const SettingEntry(
    id: 'notifications.show-content',
    section: 'notifications',
    group: 'This device',
    title: 'Show message content',
    description: 'Off shows "New message" instead of the text',
    keywords: [
      'preview',
      'privacy',
      'hide text',
      'lock screen',
      'private',
      'body',
    ],
  ),
  const SettingEntry(
    id: 'notifications.sound',
    section: 'notifications',
    group: 'This device',
    title: 'Sound',
    description: 'The notification sound, or none',
    keywords: [
      'notification sound',
      'ding',
      'chime',
      'ping',
      'beep',
      'tone',
      'ringtone',
      'alert',
      'audio',
      'noise',
      'volume',
      'mute',
      'silent',
      'custom sound',
      'upload',
    ],
  ),
  SettingEntry(
    id: 'notifications.taskbar-badge',
    section: 'notifications',
    group: 'This device',
    title: defaultTargetPlatform == TargetPlatform.windows
        ? 'Taskbar icon badge'
        : 'Dock icon unread count',
    description: 'A count or dot on the app icon for unread messages',
    keywords: const [
      'taskbar',
      'dock',
      'badge',
      'unread',
      'count',
      'counter',
      'icon',
      'dot',
      'overlay',
      'number',
    ],
    available: () => TaskbarBadge.isSupported,
  ),
  SettingEntry(
    id: 'notifications.taskbar-call',
    section: 'notifications',
    group: 'This device',
    title: 'Show a call icon on the taskbar',
    description: 'A green phone while you are in a call',
    keywords: const ['taskbar', 'call', 'phone', 'icon', 'badge', 'video'],
    available: () => TaskbarBadge.isSupported && TaskbarBadge.supportsCallIcon,
  ),
  SettingEntry(
    id: 'notifications.background-push',
    section: 'notifications',
    group: 'This device',
    title: 'Background push',
    description: 'Get notifications while dampchat is closed',
    keywords: const [
      'push',
      'firebase',
      'fcm',
      'google',
      'unifiedpush',
      'ntfy',
      'sunup',
      'distributor',
      'closed',
      'battery',
      'background',
    ],
    available: () => NotificationService.instance.remotePush.isSupported,
  ),
  const SettingEntry(
    id: 'notifications.account',
    section: 'notifications',
    group: 'Account',
    title: 'Enable notifications for this account',
    description: 'Turns off notifications in every app you are signed in to',
    keywords: [
      'all',
      'master',
      'everything',
      'mute',
      'disable',
      'turn off',
      'homeserver',
      'push rules',
    ],
  ),
  for (final group in notificationGroups.entries)
    for (final category in group.value)
      SettingEntry(
        id: 'notifications.rule.${category.id}',
        section: 'notifications',
        group: group.key,
        title: category.title,
        description: category.subtitle,
        keywords: [
          'notify',
          'notification',
          ...?_categoryKeywords[category.id],
        ],
      ),
  const SettingEntry(
    id: 'notifications.keywords',
    section: 'notifications',
    group: 'Keywords',
    title: 'Notification keywords',
    description: 'Get notified when a message contains one of these words',
    keywords: [
      'keyword',
      'words',
      'highlight',
      'trigger',
      'alert words',
      'phrases',
      'watch',
    ],
  ),
  const SettingEntry(
    id: 'notifications.rooms',
    section: 'notifications',
    group: 'Rooms',
    title: 'Rooms with their own notification setting',
    description: 'Per-room notification levels: all, mentions, off',
    keywords: [
      'room',
      'per room',
      'mute room',
      'muted',
      'mentions only',
      'override',
      'exceptions',
      'channel',
    ],
  ),

  // ── Appearance ──
  const SettingEntry(
    id: 'appearance.theme-mode',
    section: 'appearance',
    group: 'Theme',
    title: 'Light or dark mode',
    description: 'Follow the system, or always light or dark',
    keywords: [
      'dark',
      'dark mode',
      'light',
      'light mode',
      'night',
      'night mode',
      'day',
      'black',
      'white',
      'theme',
      'system',
      'auto',
      'brightness',
    ],
  ),
  const SettingEntry(
    id: 'appearance.theme-colors',
    section: 'appearance',
    group: 'Theme',
    title: 'Theme colors',
    description: 'Presets and custom colors for the dark and light themes',
    keywords: [
      'color',
      'colour',
      'colors',
      'palette',
      'accent',
      'preset',
      'custom',
      'skin',
      'style',
      'theme',
      'look',
      'dusk',
      'background color',
    ],
  ),
  const SettingEntry(
    id: 'appearance.text-size',
    section: 'appearance',
    group: 'Text',
    title: 'Text size',
    description: 'From 8 to 32 pt',
    keywords: [
      'font',
      'font size',
      'zoom',
      'scale',
      'bigger',
      'smaller',
      'larger',
      'big',
      'small',
      'large',
      'readability',
      'accessibility',
      'pt',
    ],
  ),
  const SettingEntry(
    id: 'appearance.font',
    section: 'appearance',
    group: 'Text',
    title: 'Font',
    description: 'Any font installed on this device',
    keywords: ['typeface', 'font family', 'typography', 'text', 'serif'],
  ),
  const SettingEntry(
    id: 'appearance.corners',
    section: 'appearance',
    group: 'Shape',
    title: 'Corner roundness',
    description: 'Message cards, the composer, buttons, dialogs and menus',
    keywords: ['radius', 'rounded', 'round', 'square', 'corners', 'shape'],
  ),
  const SettingEntry(
    id: 'appearance.avatars',
    section: 'appearance',
    group: 'Shape',
    title: 'Avatar shape',
    description: 'Circle, rounded or square profile pictures',
    keywords: [
      'avatar',
      'profile picture',
      'pfp',
      'icon',
      'circle',
      'square',
      'rounded',
      'shape',
    ],
  ),
  const SettingEntry(
    id: 'appearance.chat-background',
    section: 'appearance',
    group: 'Chat background',
    title: 'Default background for all rooms',
    description: 'A color or image behind messages',
    keywords: [
      'wallpaper',
      'background',
      'image',
      'picture',
      'photo',
      'chat color',
    ],
  ),
  const SettingEntry(
    id: 'appearance.share-theme',
    section: 'appearance',
    group: 'Share or reset',
    title: 'Copy, paste or reset theme',
    description: 'Share a theme with another device or a friend',
    keywords: [
      'export',
      'import',
      'share',
      'reset',
      'default',
      'restore',
      'backup',
      'clipboard',
    ],
  ),
  const SettingEntry(
    id: 'appearance.room-list-density',
    section: 'appearance',
    group: 'Room list',
    title: 'Room list density',
    description: 'Comfortable or compact rows',
    keywords: [
      'compact',
      'comfortable',
      'dense',
      'spacing',
      'padding',
      'sidebar',
      'channel list',
      'rooms',
      'size',
    ],
  ),
  const SettingEntry(
    id: 'appearance.message-style',
    section: 'appearance',
    group: 'Messages',
    title: 'Message style',
    description: 'Flat messages or each message in its own card',
    keywords: [
      'flat',
      'cards',
      'bubbles',
      'layout',
      'timeline',
      'chat style',
      'irc',
      'modern',
    ],
  ),
  const SettingEntry(
    id: 'appearance.tint-cards',
    section: 'appearance',
    group: 'Messages',
    title: 'Color cards with member colors',
    description: 'Tint message cards with the color a space gave a member',
    keywords: ['tint', 'member color', 'role color', 'colour', 'cards'],
  ),
  const SettingEntry(
    id: 'appearance.card-width',
    section: 'appearance',
    group: 'Messages',
    title: 'Card width',
    description: 'How much of the chat width each message card takes',
    keywords: ['cards', 'wide', 'narrow', 'percent', 'bubble', 'size'],
  ),

  // ── Reactions ──
  const SettingEntry(
    id: 'reactions.double-tap',
    section: 'reactions',
    title: 'Double-tap to react',
    description: 'Double-tap or double-click a message to add your reaction',
    keywords: [
      'double click',
      'quick reaction',
      'like',
      'heart',
      'tap',
      'react',
    ],
  ),
  const SettingEntry(
    id: 'reactions.double-tap-emoji',
    section: 'reactions',
    title: 'Double-tap reaction',
    description: 'Which emoji a double-tap adds',
    keywords: ['emoji', 'quick reaction', 'default reaction', 'heart', 'like'],
  ),
  const SettingEntry(
    id: 'reactions.emote-size-text',
    section: 'reactions',
    group: 'Custom emoji size',
    title: 'Custom emoji in messages',
    description: 'How big custom emoji show inside message text',
    keywords: [
      'emote size',
      'emoji size',
      'bigger',
      'smaller',
      'custom emoji',
      'emotes',
      'image pack',
      'match text size',
      'inline',
    ],
  ),
  const SettingEntry(
    id: 'reactions.emote-size-reactions',
    section: 'reactions',
    group: 'Custom emoji size',
    title: 'Custom emoji in reactions',
    description: 'How big custom emoji reactions show under messages',
    keywords: [
      'reaction size',
      'emote size',
      'bigger',
      'smaller',
      'custom reactions',
      'emotes',
      'chips',
    ],
  ),
  const SettingEntry(
    id: 'reactions.picker-size',
    section: 'reactions',
    group: 'Emoji picker',
    title: 'Emoji per row',
    description: 'How many custom and system emoji fit on a picker row',
    keywords: [
      'emoji picker',
      'columns',
      'size',
      'bigger',
      'smaller',
      'custom emoji',
      'emotes',
      'stickers',
      'grid',
    ],
  ),

  // ── Media ──
  const SettingEntry(
    id: 'media.inline-gifs',
    section: 'media',
    title: 'Show GIF links as GIFs',
    description: 'Show linked GIFs (Giphy, Tenor) in the chat',
    keywords: ['gif', 'giphy', 'tenor', 'animation', 'inline', 'embed'],
  ),
  const SettingEntry(
    id: 'media.autoplay-gifs',
    section: 'media',
    title: 'Autoplay GIFs',
    description: 'Play GIFs as soon as they appear',
    keywords: [
      'gif',
      'autoplay',
      'animation',
      'motion',
      'reduce motion',
      'play',
      'pause',
      'loop',
    ],
  ),
  const SettingEntry(
    id: 'media.gif-provider',
    section: 'media',
    title: 'GIF search provider',
    group: 'GIF search',
    description: 'Search GIFs with KLIPY or GIPHY',
    keywords: [
      'gif',
      'giphy',
      'klipy',
      'tenor',
      'provider',
      'service',
      'search',
      'picker',
      'source',
    ],
  ),
  const SettingEntry(
    id: 'media.giphy-key',
    section: 'media',
    title: 'GIPHY API key',
    group: 'GIF search',
    description: 'Your own key for GIPHY GIF search',
    keywords: ['giphy', 'gif', 'api key', 'key', 'token', 'developer'],
  ),
  const SettingEntry(
    id: 'media.animate-emotes',
    section: 'media',
    title: 'Play animated emoji',
    description: 'Custom emoji uploaded as GIFs play on repeat',
    keywords: [
      'animated',
      'emote',
      'custom emoji',
      'gif',
      'motion',
      'reduce motion',
    ],
  ),
  const SettingEntry(
    id: 'media.music-previews',
    section: 'media',
    title: 'Music link previews',
    description: 'Spotify, Apple Music and YouTube Music players',
    keywords: [
      'podcast',
      'episode',
      'artist',
      'spotify',
      'apple music',
      'youtube music',
      'song',
      'album',
      'embed',
      'preview',
      'audio',
    ],
  ),
  SettingEntry(
    id: 'media.spotify-sign-in',
    section: 'media',
    title: 'Spotify account',
    description: 'Sign in so Spotify players play whole songs',
    keywords: const [
      'spotify',
      'sign in',
      'log in',
      'login',
      'account',
      'full songs',
      'premium',
      'preview',
    ],
    available: () => SpotifyAccount.isAvailable,
  ),
  const SettingEntry(
    id: 'media.youtube-previews',
    section: 'media',
    title: 'YouTube video previews',
    description: 'Play YouTube links right in the chat',
    keywords: ['youtube', 'video', 'embed', 'thumbnail', 'player'],
  ),
  const SettingEntry(
    id: 'media.tweet-previews',
    section: 'media',
    title: 'X (Twitter) post previews',
    description: 'Show posts linked from x.com and twitter.com',
    keywords: ['twitter', 'x', 'tweet', 'post', 'embed', 'fxtwitter'],
  ),
  const SettingEntry(
    id: 'media.reddit-previews',
    section: 'media',
    title: 'Reddit post previews',
    description: 'Show posts linked from Reddit',
    keywords: ['reddit', 'post', 'comment', 'embed'],
  ),
  const SettingEntry(
    id: 'media.link-previews',
    section: 'media',
    title: 'Website link previews',
    description: 'Site, page title, description and picture under links',
    keywords: [
      'url',
      'link',
      'preview',
      'embed',
      'unfurl',
      'card',
      'website',
      'og',
    ],
  ),
  const SettingEntry(
    id: 'media.link-previews-encrypted',
    section: 'media',
    title: 'Website previews in encrypted rooms',
    description: 'Let your homeserver see links you share in encrypted rooms',
    keywords: [
      'encrypted',
      'e2ee',
      'privacy',
      'private',
      'url',
      'link',
      'preview',
    ],
  ),

  // ── Privacy ──
  const SettingEntry(
    id: 'privacy.read-receipts',
    section: 'privacy',
    title: 'Send read receipts',
    description: 'Show others which messages you have seen',
    keywords: [
      'seen',
      'read',
      'receipts',
      'read status',
      'blue ticks',
      'checkmarks',
      'ghost',
    ],
  ),
  const SettingEntry(
    id: 'privacy.typing',
    section: 'privacy',
    title: 'Send typing indicators',
    description: 'Show others when you are typing a message',
    keywords: ['typing', 'is typing', 'composing', 'ghost'],
  ),

  // ── Encryption ──
  const SettingEntry(
    id: 'encryption.backup',
    section: 'encryption',
    title: 'Key backup and recovery key',
    description: 'Verify this session, set up backup, or reset encryption',
    keywords: [
      'e2ee',
      'end to end',
      'keys',
      'recovery',
      'security key',
      'security phrase',
      'passphrase',
      'verify',
      'verification',
      'cross signing',
      'secure backup',
      'restore',
      'decrypt',
      'unable to decrypt',
      'reset',
    ],
  ),
  const SettingEntry(
    id: 'encryption.sessions',
    section: 'encryption',
    title: 'Your sessions',
    description: 'Devices signed in to your account',
    keywords: [
      'devices',
      'sessions',
      'logged in',
      'signed in',
      'verify device',
      'phone',
      'computer',
      'log out device',
    ],
  ),

  // ── App info ──
  const SettingEntry(
    id: 'app-info.version',
    section: 'app-info',
    title: 'Version',
    description: 'Which dampchat version this is',
    keywords: ['about', 'build', 'release', 'number', 'app id', 'package'],
  ),
  SettingEntry(
    id: 'app-info.updates',
    section: 'app-info',
    title: 'Updates',
    description: 'Check for a new version of dampchat',
    keywords: const [
      'update',
      'upgrade',
      'new version',
      'auto update',
      'check',
      'install',
      'download',
      'latest',
    ],
    available: () => AppUpdater.instance.supported,
  ),
  SettingEntry(
    id: 'app-info.app-menu',
    section: 'app-info',
    title: 'Show in app menu',
    description: 'Add the dampchat AppImage to the Linux application menu',
    keywords: const [
      'appimage',
      'desktop entry',
      'launcher',
      'shortcut',
      'menu',
      'pin',
      'dock',
      'install',
      'linux',
    ],
    available: () => LinuxDesktopEntry.appImagePath != null,
  ),

  // ── Sidebar links ──
  SettingEntry(
    id: SettingsAction.shortcuts,
    section: SettingsAction.shortcuts,
    title: 'Keyboard shortcuts',
    description: 'All the keys dampchat understands',
    keywords: const ['hotkeys', 'keys', 'keybindings', 'keyboard', 'ctrl'],
    available: () => !_touchFirst,
  ),
  const SettingEntry(
    id: SettingsAction.manageAccount,
    section: SettingsAction.manageAccount,
    title: 'Manage account and devices',
    description: 'Password, email and devices on your homeserver',
    keywords: [
      'account',
      'password',
      'change password',
      'email',
      'profile',
      'devices',
      'deactivate',
      'delete account',
    ],
  ),
  const SettingEntry(
    id: SettingsAction.signOut,
    section: SettingsAction.signOut,
    title: 'Sign out',
    description: 'Sign out of dampchat on this device',
    keywords: ['log out', 'logout', 'sign off', 'leave', 'exit'],
  ),
];
