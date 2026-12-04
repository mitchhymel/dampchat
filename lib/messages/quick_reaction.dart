import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../formatting/formatted_body.dart';

/// Account data holding the reaction a double tap on a message adds, so it
/// follows the user to their other devices.
/// Content: `{"key": "👍" | "mxc://…", "shortcode": "party", "enabled": true}`.
const quickReactionType = 'com.dampchat.double_tap_reaction';

const defaultQuickReaction = '👍';

class QuickReaction {
  /// A Unicode emoji, or the mxc:// URI of a custom emoji.
  final String key;

  /// The custom emoji's shortcode (without colons).
  final String? shortcode;

  /// Whether double-tapping a message reacts at all.
  final bool enabled;

  const QuickReaction({
    this.key = defaultQuickReaction,
    this.shortcode,
    this.enabled = true,
  });

  bool get isCustom => key.startsWith('mxc://');

  /// How to name it in text: the emoji, or `:shortcode:`.
  String get label => isCustom ? ':${shortcode ?? 'custom'}:' : key;

  static QuickReaction of(Client client) {
    final content = client.accountData[quickReactionType]?.content;
    if (content == null) return const QuickReaction();
    final key = content.tryGet<String>('key');
    return QuickReaction(
      key: key == null || key.isEmpty ? defaultQuickReaction : key,
      shortcode: content.tryGet<String>('shortcode'),
      enabled: content.tryGet<bool>('enabled') ?? true,
    );
  }

  Future<void> save(Client client) => client.setAccountData(
    client.userID!,
    quickReactionType,
    {'key': key, 'shortcode': ?shortcode, 'enabled': enabled},
  );
}

/// Draws a reaction key: the emoji as text, or a custom emoji's image.
class ReactionGlyph extends StatelessWidget {
  final Client client;
  final String reactionKey;
  final double size;
  final String? alt;

  const ReactionGlyph({
    required this.client,
    required this.reactionKey,
    this.size = 24,
    this.alt,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    if (reactionKey.startsWith('mxc://')) {
      return InlineMxcImage(
        client: client,
        mxc: Uri.parse(reactionKey),
        height: size,
        alt: alt ?? '',
      );
    }
    return Text(reactionKey, style: TextStyle(fontSize: size));
  }
}
