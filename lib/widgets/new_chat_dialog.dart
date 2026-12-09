import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../calls/rtc_membership.dart';
import '../rooms/explore_rooms_page.dart';

/// Returned by the dialog when the user picks "Explore public rooms".
const _explore = '\u0000explore';

/// Asks for a user ID, room address or new room name, then starts a direct
/// chat, joins the room, or creates an encrypted room. Returns the room ID,
/// or null if cancelled.
Future<String?> showNewChatDialog(BuildContext context, Client client) async {
  final messenger = ScaffoldMessenger.of(context);
  final input = await showDialog<String>(
    context: context,
    builder: (_) => const _NewChatDialog(),
  );
  if (input == null || input.isEmpty) return null;
  if (input == _explore) {
    if (!context.mounted) return null;
    return showExploreRooms(context, client);
  }
  try {
    if (input.startsWith('@')) {
      return await client.startDirectChat(input, enableEncryption: true);
    }
    if (input.startsWith('#') || input.startsWith('!')) {
      if (!context.mounted) return null;
      return await joinByAddress(context, client, input);
    }
    // New rooms are always end-to-end encrypted.
    return await client.createGroupChat(
      groupName: input,
      enableEncryption: true,
      powerLevelContentOverride: callPowerLevelOverride(),
    );
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.toString())));
    return null;
  }
}

class _NewChatDialog extends StatefulWidget {
  const _NewChatDialog();

  @override
  State<_NewChatDialog> createState() => _NewChatDialogState();
}

class _NewChatDialogState extends State<_NewChatDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New chat'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        onSubmitted: (_) => _submit(),
        decoration: const InputDecoration(
          border: OutlineInputBorder(),
          hintText: '@user:server, #room:server or a new room name',
          helperMaxLines: 3,
          helperText:
              'A user ID starts a direct chat, a room address joins '
              'it, anything else creates a new encrypted room.',
        ),
      ),
      actions: [
        TextButton.icon(
          icon: const Icon(Icons.travel_explore, size: 18),
          onPressed: () => Navigator.of(context).pop(_explore),
          label: const Text('Explore public rooms'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Go')),
      ],
    );
  }
}
