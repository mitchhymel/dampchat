import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'room_page.dart';

/// Joined and invited rooms, newest activity first (the SDK keeps
/// [Client.rooms] sorted). Spaces are shown with their own icon; a proper
/// space browser is a follow-up.
class RoomListPage extends StatelessWidget {
  final Client client;

  const RoomListPage({required this.client, super.key});

  void _open(BuildContext context, Room room) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => RoomPage(room: room)));
  }

  Future<void> _newChat(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final input = await showDialog<String>(
      context: context,
      builder: (_) => const _NewChatDialog(),
    );
    if (input == null || input.isEmpty) return;
    try {
      final String roomId;
      if (input.startsWith('@')) {
        roomId = await client.startDirectChat(input, enableEncryption: true);
      } else if (input.startsWith('#') || input.startsWith('!')) {
        roomId = await client.joinRoom(input);
      } else {
        // New rooms are always end-to-end encrypted.
        roomId = await client.createGroupChat(
          groupName: input,
          enableEncryption: true,
        );
      }
      final room = client.getRoomById(roomId);
      if (room != null && context.mounted) _open(context, room);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chats'),
        actions: [
          PopupMenuButton<void>(
            itemBuilder: (_) => [
              PopupMenuItem(
                onTap: client.logout,
                child: const Text('Sign out'),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'New chat',
        onPressed: () => _newChat(context),
        child: const Icon(Icons.edit_outlined),
      ),
      body: StreamBuilder(
        stream: client.onSync.stream,
        builder: (context, _) {
          final rooms = client.rooms;
          if (rooms.isEmpty) {
            return Center(
              child: client.prevBatch == null
                  ? const CircularProgressIndicator()
                  : const Text('No chats yet. Tap the pencil to start one.'),
            );
          }
          return ListView.builder(
            itemCount: rooms.length,
            itemBuilder: (context, i) => _RoomTile(
              room: rooms[i],
              onTap: () => _open(context, rooms[i]),
            ),
          );
        },
      ),
    );
  }
}

class _RoomTile extends StatelessWidget {
  final Room room;
  final VoidCallback onTap;

  const _RoomTile({required this.room, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final name = room.getLocalizedDisplayname();
    final invited = room.membership == Membership.invite;
    final preview = invited
        ? 'Invitation'
        : room.lastEvent?.calcLocalizedBody(
                const MatrixDefaultLocalizations(),
                hideReply: true,
                plaintextBody: true,
                removeMarkdown: true,
              ) ??
              '';
    return ListTile(
      leading: CircleAvatar(
        child: room.isSpace
            ? const Icon(Icons.workspaces_outlined)
            : Text(name.isEmpty ? '?' : name.characters.first.toUpperCase()),
      ),
      title: Row(
        children: [
          if (room.encrypted)
            const Padding(
              padding: EdgeInsets.only(right: 4),
              child: Icon(Icons.lock_outline, size: 16),
            ),
          Expanded(
            child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
      subtitle: Text(preview, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: room.notificationCount > 0
          ? Badge(label: Text('${room.notificationCount}'))
          : null,
      onTap: onTap,
    );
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
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Go')),
      ],
    );
  }
}
