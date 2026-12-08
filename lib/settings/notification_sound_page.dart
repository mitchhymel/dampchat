import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;

import '../formatting/links.dart';
import '../notifications/custom_sound_store.dart';
import '../notifications/notification_prefs.dart';
import '../notifications/notification_service.dart';
import '../notifications/notification_sounds.dart';
import '../notifications/sound_player.dart';
import '../theme/dampchat_theme.dart';

/// Freesound search for notification sounds anyone may use (CC0).
const freesoundCc0Url =
    'https://freesound.org/search/?q=notification'
    '&f=license%3A%22Creative+Commons+0%22&s=Downloads+desc';

const _uploadExtensions = [
  'wav',
  'mp3',
  'ogg',
  'oga',
  'opus',
  'm4a',
  'aac',
  'flac',
];

/// The label for the current sound choice, for the Settings row.
String soundChoiceLabel(NotificationPrefs prefs) {
  switch (prefs.sound) {
    case SoundChoice.none:
      return 'None';
    case SoundChoice.system:
      return 'System default';
    case SoundChoice.custom:
      return prefs.customSoundName ?? 'Your sound';
  }
  return bundledSound(prefs.sound)?.name ?? 'System default';
}

/// Settings > Notifications > Sound: pick the new-message sound, hear it,
/// or upload your own.
class NotificationSoundPage extends StatefulWidget {
  const NotificationSoundPage({super.key});

  @override
  State<NotificationSoundPage> createState() => _NotificationSoundPageState();
}

class _NotificationSoundPageState extends State<NotificationSoundPage> {
  NotificationService get service => NotificationService.instance;
  NotificationPrefs get prefs => service.prefs;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    prefs.addListener(_refresh);
  }

  @override
  void dispose() {
    prefs.removeListener(_refresh);
    SoundPlayer.stop();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _snack(String text) =>
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(text)));

  Future<void> _choose(String choice, {bool preview = true}) async {
    if (choice == prefs.sound) {
      if (preview) _preview(choice);
      return;
    }
    await prefs.setSound(choice);
    await service.notifier.applySoundChoice();
    if (preview) _preview(choice);
  }

  void _preview(String choice) {
    final bundled = bundledSound(choice);
    if (bundled != null) {
      SoundPlayer.playAsset(bundled.assetPath);
    } else if (choice == SoundChoice.custom) {
      final file = prefs.customSoundFile;
      if (file != null) SoundPlayer.playFile(file);
    }
  }

  Future<void> _upload() async {
    final List<PlatformFile> picked;
    try {
      picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: _uploadExtensions,
      );
    } catch (e) {
      _snack("Couldn't open the file picker: $e");
      return;
    }
    if (picked.isEmpty) return;
    final file = picked.first;
    setState(() => _uploading = true);
    try {
      final bytes = await file.readAsBytes();
      if (bytes.length > maxCustomSoundBytes) {
        _snack(
          'That file is too big. Pick one under '
          '${maxCustomSoundBytes ~/ (1024 * 1024)} MB (a few seconds long).',
        );
        return;
      }
      final mime =
          lookupMimeType(file.name, headerBytes: bytes) ??
          'audio/${p.extension(file.name).replaceFirst('.', '')}';
      if (!mime.startsWith('audio/') && mime != 'video/ogg') {
        _snack("That doesn't look like a sound file.");
        return;
      }
      final oldFile = prefs.customSoundFile;
      final oldUri = prefs.customSoundUri;
      final version = prefs.customSoundVersion + 1;
      final saved = await saveCustomSound(
        bytes,
        name: file.name,
        mimeType: mime == 'video/ogg' ? 'audio/ogg' : mime,
        version: version,
      );
      await prefs.setCustomSound(
        name: file.name,
        file: saved.file,
        androidUri: saved.androidUri,
        version: version,
      );
      await deleteCustomSound(file: oldFile, androidUri: oldUri);
      await _choose(SoundChoice.custom);
      if (!kIsWeb &&
          defaultTargetPlatform == TargetPlatform.android &&
          saved.androidUri == null) {
        _snack(
          'Saved. This version of Android only plays the system sound for '
          'notifications, so you will hear that instead.',
        );
      }
    } catch (e) {
      _snack("Couldn't use that file: $e");
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _removeCustom() async {
    final file = prefs.customSoundFile;
    final uri = prefs.customSoundUri;
    if (prefs.sound == SoundChoice.custom) {
      await _choose(SoundChoice.defaultChoice, preview: false);
    }
    await prefs.setCustomSound();
    await deleteCustomSound(file: file, androidUri: uri);
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final custom = prefs.customSoundFile;
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(title: const Text('Notification sound')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: RadioGroup<String>(
                groupValue: prefs.sound,
                onChanged: (v) {
                  if (v != null) _choose(v);
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Hint(
                      'Plays for new messages that notify you on this '
                      'device. Muted rooms, rooms set to mentions only, your '
                      'own messages and the room you have open stay quiet. '
                      'Tap a sound to hear it.',
                    ),
                    const RadioListTile<String>(
                      value: SoundChoice.none,
                      title: Text('None'),
                    ),
                    RadioListTile<String>(
                      value: SoundChoice.system,
                      title: const Text('System default'),
                      subtitle: Text(_systemSubtitle),
                    ),
                    const _Heading('Sounds'),
                    for (final sound in notificationSounds)
                      RadioListTile<String>(
                        value: sound.id,
                        title: Text(sound.name),
                        subtitle: Text(sound.credit),
                        secondary: IconButton(
                          tooltip: 'Play',
                          icon: const Icon(Icons.play_arrow_rounded),
                          onPressed: () =>
                              SoundPlayer.playAsset(sound.assetPath),
                        ),
                      ),
                    const _Heading('Your own sound'),
                    if (custom != null)
                      RadioListTile<String>(
                        value: SoundChoice.custom,
                        title: Text(
                          prefs.customSoundName ?? 'Your sound',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        secondary: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Play',
                              icon: const Icon(Icons.play_arrow_rounded),
                              onPressed: () => SoundPlayer.playFile(custom),
                            ),
                            IconButton(
                              tooltip: 'Remove',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: _removeCustom,
                            ),
                          ],
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: _uploading ? null : _upload,
                            icon: _uploading
                                ? const SizedBox.square(
                                    dimension: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.upload_file),
                            label: Text(
                              custom == null
                                  ? 'Upload a sound'
                                  : 'Upload a different sound',
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () => openLink(context, freesoundCc0Url),
                            icon: const Icon(Icons.open_in_new, size: 18),
                            label: const Text('Find free sounds on Freesound'),
                          ),
                        ],
                      ),
                    ),
                    _Hint(_uploadHint),
                    const _Heading('Credits'),
                    const _Hint(
                      'Ocean sounds by Guilherme Marçal Silva, from the KDE '
                      'Ocean sound theme (CC BY-SA 4.0). Oxygen sounds by '
                      'Nuno Filipe Povoa, from KDE Oxygen sounds (LGPL 3 or '
                      'later). Droplet, Ping and Pop were made for dampchat '
                      '(CC0).',
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Wrap(
                        children: [
                          TextButton(
                            onPressed: () => openLink(
                              context,
                              'https://invent.kde.org/plasma/ocean-sound-theme',
                            ),
                            child: const Text('Ocean sound theme'),
                          ),
                          TextButton(
                            onPressed: () => openLink(
                              context,
                              'https://invent.kde.org/plasma/oxygen-sounds',
                            ),
                            child: const Text('Oxygen sounds'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 32),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String get _systemSubtitle {
    if (kIsWeb) return 'Whatever your browser and system do';
    return switch (defaultTargetPlatform) {
      TargetPlatform.windows => 'The Windows notification sound',
      TargetPlatform.android => 'Your phone\'s notification sound',
      TargetPlatform.iOS => 'The iOS notification sound',
      _ => 'Your system\'s notification sound',
    };
  }

  String get _uploadHint {
    final base =
        'A short WAV or MP3 (a few seconds) works everywhere. '
        'It stays on this device.';
    if (kIsWeb) {
      return '$base Up to 1 MB. The browser plays it while dampchat is '
          'open in a tab.';
    }
    return switch (defaultTargetPlatform) {
      TargetPlatform.android =>
        '$base It is also added to your phone\'s notification sounds, so it '
            'plays when dampchat is closed too.',
      TargetPlatform.iOS =>
        '$base It plays while dampchat is open; when it is closed, '
            'notifications use the iOS sound.',
      _ => base,
    };
  }
}

class _Heading extends StatelessWidget {
  final String title;

  const _Heading(this.title);

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          color: c.accent,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  final String text;

  const _Hint(this.text);

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Text(text, style: TextStyle(color: c.muted, fontSize: 13)),
    );
  }
}
