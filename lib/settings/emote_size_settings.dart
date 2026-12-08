import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../emotes/image_packs.dart';
import '../formatting/formatted_body.dart';
import '../theme/dampchat_theme.dart';
import 'emote_size_prefs.dart';
import 'setting_anchor.dart';

/// Settings › Reactions: how big custom emoji show in messages and in
/// reaction chips, each with a live preview.
class EmoteSizeSettings extends StatelessWidget {
  final Client client;

  const EmoteSizeSettings({required this.client, super.key});

  @override
  Widget build(BuildContext context) {
    // A couple of the user's own custom emoji to preview with.
    final emotes = [
      for (final p in allKnownPacks(client))
        for (final img in p.imagesFor(ImagePackUsage.emoticon).values) img.url,
    ].take(3).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingAnchor(
          id: 'reactions.emote-size-text',
          child: _TextEmoteSetting(client: client, emotes: emotes),
        ),
        SettingAnchor(
          id: 'reactions.emote-size-reactions',
          child: _ReactionEmoteSetting(client: client, emotes: emotes),
        ),
      ],
    );
  }
}

Widget _emote(
  BuildContext context,
  Client client,
  List<Uri> emotes,
  int i,
  double height,
) {
  if (emotes.isEmpty) {
    return Icon(
      Icons.image_outlined,
      size: height,
      color: DampColors.of(context).muted,
    );
  }
  return InlineMxcImage(
    client: client,
    mxc: emotes[i % emotes.length],
    height: height,
    alt: '',
  );
}

class _TextEmoteSetting extends StatelessWidget {
  final Client client;
  final List<Uri> emotes;

  const _TextEmoteSetting({required this.client, required this.emotes});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final textScale = MediaQuery.textScalerOf(context).scale(100) / 100;
    // What "match text size" looks like right now, in on-screen pixels.
    final matching = (EmoteSizePrefs.textEmoteBase * textScale)
        .clamp(EmoteSizePrefs.minTextEmote, EmoteSizePrefs.maxTextEmote)
        .roundToDouble();
    return ValueListenableBuilder<double?>(
      valueListenable: EmoteSizePrefs.textEmote,
      builder: (context, fixed, _) {
        final value = fixed ?? matching;
        Widget emote(int i) => TextEmoteSize(
          builder: (context, h) => _emote(context, client, emotes, i, h),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              title: const Text('Custom emoji in messages'),
              subtitle: const Text(
                'How big custom emoji show inside message text. The rest of '
                'the message keeps your text size.',
              ),
              trailing: Text(
                '${value.round()} px',
                style: TextStyle(
                  color: fixed == null ? c.muted : c.text,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Slider(
              value: value,
              min: EmoteSizePrefs.minTextEmote,
              max: EmoteSizePrefs.maxTextEmote,
              divisions:
                  ((EmoteSizePrefs.maxTextEmote - EmoteSizePrefs.minTextEmote) /
                          2)
                      .round(),
              label: '${value.round()} px',
              onChanged: (v) => EmoteSizePrefs.setTextEmote(v.roundToDouble()),
            ),
            SwitchListTile(
              value: fixed == null,
              onChanged: (v) =>
                  EmoteSizePrefs.setTextEmote(v ? null : matching),
              title: const Text('Match text size'),
              subtitle: const Text(
                'Custom emoji grow and shrink with Appearance › Text size. '
                'Moving the slider turns this off.',
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.sidebar,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text.rich(
                  TextSpan(
                    style: TextStyle(color: c.text, fontSize: 15),
                    children: [
                      const TextSpan(text: 'Nice work '),
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: emote(0),
                      ),
                      const TextSpan(text: ' see you tomorrow '),
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: emote(1),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ReactionEmoteSetting extends StatelessWidget {
  final Client client;
  final List<Uri> emotes;

  const _ReactionEmoteSetting({required this.client, required this.emotes});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return ValueListenableBuilder<double>(
      valueListenable: EmoteSizePrefs.reaction,
      builder: (context, value, _) {
        Widget chip(int i, int count, bool mine) => Container(
          margin: const EdgeInsets.only(right: 6),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: mine ? c.accent.withValues(alpha: 0.18) : c.input,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: mine ? c.accent : c.input),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _emote(context, client, emotes, i, value),
              const SizedBox(width: 5),
              Text(
                '$count',
                style: TextStyle(
                  color: mine ? c.accent : c.muted,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              title: const Text('Custom emoji in reactions'),
              subtitle: const Text(
                'How big custom emoji reactions show under messages.',
              ),
              trailing: Text(
                '${value.round()} px',
                style: TextStyle(
                  color: c.text,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Slider(
              value: value,
              min: EmoteSizePrefs.minReaction,
              max: EmoteSizePrefs.maxReaction,
              divisions:
                  ((EmoteSizePrefs.maxReaction - EmoteSizePrefs.minReaction) /
                          2)
                      .round(),
              label: '${value.round()} px',
              onChanged: (v) => EmoteSizePrefs.setReaction(v.roundToDouble()),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Wrap(
                runSpacing: 6,
                children: [
                  chip(0, 3, true),
                  chip(1, 1, false),
                  chip(2, 2, false),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
