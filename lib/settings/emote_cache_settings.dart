import 'package:material_ui/material_ui.dart';

import '../emotes/emote_cache.dart';
import '../media/media_info.dart';
import '../theme/dampchat_theme.dart';
import 'setting_anchor.dart';

/// Settings › Reactions › Custom emoji downloads: whether every custom emoji the user
/// can use is downloaded ahead of time, and how much space the saved
/// emoji take on this device. Not shown on web, which keeps no files.
class EmoteCacheSettings extends StatelessWidget {
  const EmoteCacheSettings({super.key});

  Future<void> _clear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete saved custom emoji?'),
        content: Text(
          EmoteCache.prefetchEnabled.value
              ? 'The custom emoji saved on this device are deleted, then '
                    'downloaded again from your server.'
              : 'The custom emoji saved on this device are deleted. They are '
                    'downloaded again when they next show up.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await EmoteCache.clear(redownload: true);
  }

  @override
  Widget build(BuildContext context) {
    if (!EmoteCache.supported) return const SizedBox.shrink();
    final c = DampColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingAnchor(
          id: 'reactions.emote-prefetch',
          child: ValueListenableBuilder<bool>(
            valueListenable: EmoteCache.prefetchEnabled,
            builder: (context, on, _) => SwitchListTile(
              value: on,
              onChanged: EmoteCache.setPrefetchEnabled,
              title: const Text('Download all custom emoji'),
              subtitle: const Text(
                'Save every custom emoji from your own pack and from the '
                'rooms and spaces you are in on this device, so they show '
                'straight away, even offline. When off, emoji are saved the '
                'first time they show up.',
              ),
            ),
          ),
        ),
        SettingAnchor(
          id: 'reactions.emote-storage',
          child: ListenableBuilder(
            listenable: Listenable.merge([
              EmoteCache.disk,
              EmoteCache.progress,
            ]),
            builder: (context, _) {
              final count = EmoteCache.disk.count;
              final progress = EmoteCache.progress.value;
              final size =
                  '${formatBytes(EmoteCache.disk.bytes)} · $count emoji';
              return ListTile(
                title: const Text('Custom emoji storage'),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(size),
                    if (progress != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Downloading ${progress.done} of ${progress.total}…',
                        style: TextStyle(color: c.muted, fontSize: 13),
                      ),
                      const SizedBox(height: 4),
                      LinearProgressIndicator(
                        value: progress.total == 0
                            ? null
                            : progress.done / progress.total,
                      ),
                    ],
                  ],
                ),
                trailing: TextButton(
                  onPressed: count == 0 ? null : () => _clear(context),
                  child: const Text('Clear'),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
