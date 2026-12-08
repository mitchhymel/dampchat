import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../notifications/notification_prefs.dart';
import '../notifications/notification_service.dart';
import '../notifications/taskbar_badge.dart';
import '../notifications/push_rule_categories.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';
import 'notification_sound_page.dart';
import 'push_provider_settings.dart';
import 'setting_anchor.dart';
import '../widgets/hover_ink.dart';

/// Settings › Notifications.
///
/// "This device" settings live on the device. Everything under "Account" is
/// a Matrix push rule on the homeserver, so it applies to every app the user
/// is signed in to (Element, FluffyChat...) and decides what the server
/// pushes at all.
class NotificationSettings extends StatefulWidget {
  final Client client;

  const NotificationSettings({required this.client, super.key});

  @override
  State<NotificationSettings> createState() => _NotificationSettingsState();
}

class _NotificationSettingsState extends State<NotificationSettings> {
  /// Values switched in the UI that the server hasn't confirmed yet.
  final _pending = <String, bool>{};
  final _keyword = TextEditingController();
  String? _error;
  bool? _permission;
  late final StreamSubscription<SyncUpdate> _syncSub;

  Client get client => widget.client;
  NotificationService get service => NotificationService.instance;

  @override
  void initState() {
    super.initState();
    service.prefs.addListener(_refresh);
    service.remotePush.addListener(_refresh);
    // Push rules arrive as account data in sync.
    _syncSub = client.onSync.stream
        .where(
          (s) =>
              s.accountData?.any((e) => e.type == EventTypes.PushRules) ??
              false,
        )
        .listen((_) => _refresh());
    _checkPermission();
  }

  @override
  void dispose() {
    service.prefs.removeListener(_refresh);
    service.remotePush.removeListener(_refresh);
    _syncSub.cancel();
    _keyword.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _checkPermission() async {
    final granted = await service.notifier.hasPermission();
    if (mounted) setState(() => _permission = granted);
  }

  /// Runs a push rule change: shows [value] straight away, then waits for
  /// the server's updated rules to come back through sync.
  Future<void> _change(
    String key,
    bool value,
    Future<void> Function() run,
  ) async {
    setState(() {
      _pending[key] = value;
      _error = null;
    });
    try {
      final synced = client.onSync.stream
          .firstWhere(
            (s) =>
                s.accountData?.any((e) => e.type == EventTypes.PushRules) ??
                false,
          )
          .timeout(const Duration(seconds: 15));
      await run();
      await synced.catchError((_) => SyncUpdate(nextBatch: ''));
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not save: $e');
    } finally {
      if (mounted) setState(() => _pending.remove(key));
    }
  }

  Future<void> _addKeyword() async {
    final keyword = _keyword.text.trim();
    if (keyword.isEmpty) return;
    _keyword.clear();
    await _change(
      'kw:$keyword',
      true,
      () => client.setPushRule(
        PushRuleKind.content,
        keywordRuleId(keyword),
        keywordActions,
        pattern: keyword,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final rules = client.globalPushRules;
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(title: const Text('Notifications')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Text(_error!, style: TextStyle(color: c.danger)),
                    ),
                  ..._deviceSection(c),
                  if (rules == null)
                    const _Hint(
                      'Your homeserver has not sent notification rules yet.',
                    )
                  else ...[
                    ..._accountSection(c, rules),
                    ..._keywordSection(c, rules),
                    ..._roomSection(c),
                  ],
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _deviceSection(DampColors c) {
    final prefs = service.prefs;
    final push = service.remotePush;
    return [
      const _Heading('This device'),
      SettingAnchor(
        id: 'notifications.show-on-device',
        child: SwitchListTile(
          title: const Text('Show notifications on this device'),
          subtitle: const Text('Only affects this device'),
          value: prefs.showOnDevice,
          onChanged: (v) => service.setShowOnDevice(v).then((_) {
            _checkPermission();
          }),
        ),
      ),
      SettingAnchor(
        id: 'notifications.show-content',
        child: SwitchListTile(
          title: const Text('Show message content'),
          subtitle: const Text('Off shows "New message" instead of the text'),
          value: prefs.showPreview,
          onChanged: prefs.showOnDevice ? service.setShowPreview : null,
        ),
      ),
      SettingAnchor(
        id: 'notifications.sound',
        child: ListTile(
          enabled: prefs.showOnDevice,
          leading: const Icon(Icons.music_note_outlined),
          title: const Text('Sound'),
          subtitle: Text(soundChoiceLabel(prefs)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const NotificationSoundPage(),
            ),
          ),
        ),
      ),
      if (prefs.showOnDevice && _permission == false)
        ListTile(
          leading: Icon(Icons.notifications_off_outlined, color: c.danger),
          title: Text(
            kIsWeb
                ? 'Your browser is blocking notifications'
                : 'Notifications are turned off for dampchat in system '
                      'settings',
          ),
          trailing: FilledButton(
            onPressed: () async {
              await service.notifier.requestPermission();
              await _checkPermission();
            },
            child: const Text('Allow'),
          ),
        ),
      if (TaskbarBadge.isSupported) ...[
        SettingAnchor(
          id: 'notifications.taskbar-badge',
          child: ListTile(
            title: Text(
              defaultTargetPlatform == TargetPlatform.windows
                  ? 'Taskbar icon badge'
                  : 'Dock icon unread count',
            ),
            subtitle: Text(
              defaultTargetPlatform == TargetPlatform.windows
                  ? 'A red count for mentions, direct messages and invites; a '
                        'dot for other unread messages. Muted rooms never count.'
                  : 'Shown by docks that support unread counts (Ubuntu Dock, '
                        'KDE Plasma, Dash to Dock, Plank). Run '
                        'install-desktop-entry.sh from the app folder once so '
                        'the dock can find dampchat.',
            ),
            trailing: DropdownButton<TaskbarBadgeMode>(
              mouseCursor: clickCursor,
              value: prefs.taskbarBadge,
              onChanged: (v) {
                if (v != null) prefs.setTaskbarBadge(v);
              },
              items: [
                for (final m in TaskbarBadgeMode.values)
                  DropdownMenuItem(value: m, child: Text(m.label)),
              ],
            ),
          ),
        ),
        if (TaskbarBadge.supportsCallIcon)
          SettingAnchor(
            id: 'notifications.taskbar-call',
            child: SwitchListTile(
              title: const Text('Show a call icon on the taskbar'),
              subtitle: const Text('A green phone while you are in a call'),
              value: prefs.taskbarCall,
              onChanged: prefs.setTaskbarCall,
            ),
          ),
      ],
      if (push.isSupported)
        SettingAnchor(
          id: 'notifications.background-push',
          child: PushProviderSettings(push: push, prefs: prefs),
        )
      else
        _Hint(
          kIsWeb
              ? 'Notifications show while dampchat is open in a tab.'
              : 'Notifications show while dampchat is running. Push while '
                    'it is closed is not set up for this platform yet.',
        ),
    ];
  }

  List<Widget> _accountSection(DampColors c, PushRuleSet rules) {
    final master = rules.find(masterRule);
    final masterOn = _pending['master'] ?? (master == null || !master.enabled);
    final widgets = <Widget>[
      const _Heading(
        'Account',
        subtitle: 'Saved on your homeserver and shared with your other apps',
      ),
      SettingAnchor(
        id: 'notifications.account',
        child: SwitchListTile(
          title: const Text('Enable notifications for this account'),
          value: masterOn,
          onChanged: master == null
              ? null
              : (v) => _change(
                  'master',
                  v,
                  () => setRuleOn(client, master, masterRule, v),
                ),
        ),
      ),
    ];
    for (final group in notificationGroups.entries) {
      final tiles = <Widget>[];
      for (final category in group.value) {
        final on = isCategoryOn(rules, category);
        if (on == null) continue; // The server doesn't have these rules.
        tiles.add(
          SettingAnchor(
            id: 'notifications.rule.${category.id}',
            child: SwitchListTile(
              title: Text(category.title),
              subtitle: Text(category.subtitle),
              value: _pending[category.id] ?? on,
              onChanged: masterOn
                  ? (v) => _change(
                      category.id,
                      v,
                      () => setCategoryOn(client, category, v),
                    )
                  : null,
            ),
          ),
        );
      }
      if (tiles.isEmpty) continue;
      widgets
        ..add(_Subheading(group.key))
        ..addAll(tiles);
    }
    return widgets;
  }

  List<Widget> _keywordSection(DampColors c, PushRuleSet rules) {
    final keywords = rules.keywordRules;
    return [
      SettingAnchor(
        id: 'notifications.keywords',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Heading(
              'Keywords',
              subtitle:
                  'Get notified when a message contains one of these words',
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final rule in keywords)
                    InputChip(
                      mouseCursor: clickCursor,
                      label: Text(rule.pattern ?? rule.ruleId),
                      selected: _pending['kw:${rule.ruleId}'] ?? rule.enabled,
                      showCheckmark: false,
                      tooltip: rule.enabled
                          ? 'Tap to pause this keyword'
                          : 'Paused. Tap to turn back on',
                      onSelected: (v) => _change(
                        'kw:${rule.ruleId}',
                        v,
                        () => client.setPushRuleEnabled(
                          PushRuleKind.content,
                          rule.ruleId,
                          v,
                        ),
                      ),
                      onDeleted: () => _change(
                        'kw:${rule.ruleId}',
                        false,
                        () => client.deletePushRule(
                          PushRuleKind.content,
                          rule.ruleId,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _keyword,
                      decoration: const InputDecoration(
                        hintText: 'Add a keyword',
                        isDense: true,
                      ),
                      onSubmitted: (_) => _addKeyword(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: 'Add keyword',
                    icon: const Icon(Icons.add),
                    onPressed: _addKeyword,
                  ),
                ],
              ),
            ),
            const _Hint(
              'In encrypted rooms your homeserver can\'t read messages, so '
              'mentions and keywords there only notify while "Group messages" is '
              'on; dampchat then checks them on this device.',
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _roomSection(DampColors c) {
    final overridden = [
      for (final room in client.rooms)
        if (room.membership == Membership.join &&
            !room.isSpace &&
            room.pushRuleState != PushRuleState.notify)
          room,
    ];
    return [
      SettingAnchor(
        id: 'notifications.rooms',
        child: const _Heading(
          'Rooms',
          subtitle: 'Rooms with their own notification setting',
        ),
      ),
      if (overridden.isEmpty)
        const _Hint(
          'None yet. Change a room\'s notifications from the ⋮ menu in its '
          'header.',
        ),
      for (final room in overridden)
        ListTile(
          leading: MxcAvatar(
            client: client,
            mxc: room.avatar,
            name: room.getLocalizedDisplayname(),
            size: 32,
          ),
          title: Text(
            room.getLocalizedDisplayname(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: RoomNotificationMenu(
            room: room,
            onError: (e) {
              setState(() => _error = 'Could not save: $e');
            },
          ),
        ),
    ];
  }
}

/// Labels for a room's notification level.
String pushRuleStateLabel(PushRuleState state) => switch (state) {
  PushRuleState.notify => 'All messages',
  PushRuleState.mentionsOnly => 'Mentions & keywords',
  PushRuleState.dontNotify => 'Off',
};

IconData pushRuleStateIcon(PushRuleState state) => switch (state) {
  PushRuleState.notify => Icons.notifications_outlined,
  PushRuleState.mentionsOnly => Icons.alternate_email,
  PushRuleState.dontNotify => Icons.notifications_off_outlined,
};

/// Dropdown to pick a room's notification level.
class RoomNotificationMenu extends StatefulWidget {
  final Room room;
  final void Function(Object error)? onError;

  const RoomNotificationMenu({required this.room, this.onError, super.key});

  @override
  State<RoomNotificationMenu> createState() => _RoomNotificationMenuState();
}

class _RoomNotificationMenuState extends State<RoomNotificationMenu> {
  PushRuleState? _pending;

  Future<void> _set(PushRuleState state) async {
    setState(() => _pending = state);
    try {
      await widget.room.setPushRuleState(state);
      // Wait for the new rules to sync back before dropping the override.
      await widget.room.client.onSync.stream
          .firstWhere(
            (s) =>
                s.accountData?.any((e) => e.type == EventTypes.PushRules) ??
                false,
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      widget.onError?.call(e);
    } finally {
      if (mounted) setState(() => _pending = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _pending ?? widget.room.pushRuleState;
    return DropdownButton<PushRuleState>(
      mouseCursor: clickCursor,
      value: state,
      underline: const SizedBox.shrink(),
      onChanged: (s) {
        if (s != null && s != state) _set(s);
      },
      items: [
        for (final s in PushRuleState.values)
          DropdownMenuItem(value: s, child: Text(pushRuleStateLabel(s))),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  final String title;
  final String? subtitle;

  const _Heading(this.title, {this.subtitle});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title.toUpperCase(),
            style: TextStyle(
              color: c.accent,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(subtitle!, style: TextStyle(color: c.muted, fontSize: 13)),
          ],
        ],
      ),
    );
  }
}

class _Subheading extends StatelessWidget {
  final String title;

  const _Subheading(this.title);

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Text(
        title,
        style: TextStyle(
          color: c.text,
          fontSize: 14,
          fontWeight: FontWeight.w600,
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
