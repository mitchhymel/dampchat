import 'package:matrix/matrix.dart';

/// A push rule action tweak, e.g. `{"set_tweak": "sound", "value": "default"}`.
Map<String, Object?> _tweak(String name, [Object? value]) => {
  'set_tweak': name,
  'value': ?value,
};

final _sound = _tweak('sound', 'default');
final _ring = _tweak('sound', 'ring');
final _highlight = _tweak('highlight');

/// One rule, by kind and id, plus the actions it should get when turned on.
/// These "on" actions are the defaults from the Matrix spec, so switching a
/// category off and on again lands back on stock behaviour.
class RuleRef {
  final PushRuleKind kind;
  final String id;
  final List<Object?> onActions;

  /// Rules whose `enabled` flag means "notifications are suppressed"
  /// (`.m.rule.master`, `.m.rule.suppress_notices`): turning the category
  /// on disables the rule instead of changing its actions.
  final bool inverted;

  RuleRef(this.kind, this.id, [List<Object?>? onActions, this.inverted = false])
    : onActions = onActions ?? const ['notify'];
}

/// A user-facing kind of notification, backed by one or more push rules.
class NotificationCategory {
  final String id;
  final String title;
  final String subtitle;
  final List<RuleRef> rules;

  NotificationCategory({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.rules,
  });
}

/// The account-wide switch. When `.m.rule.master` is enabled, nothing notifies.
final masterRule = RuleRef(
  PushRuleKind.override,
  '.m.rule.master',
  const [],
  true,
);

/// Notification kinds shown in Settings, grouped by heading. Categories are
/// only shown when the server has at least one of their rules, so older
/// servers without e.g. poll rules just don't list polls.
final notificationGroups = <String, List<NotificationCategory>>{
  'Messages': [
    NotificationCategory(
      id: 'dm',
      title: 'Direct messages',
      subtitle: 'New messages in one-to-one chats',
      rules: [
        RuleRef(PushRuleKind.underride, '.m.rule.room_one_to_one', [
          'notify',
          _sound,
        ]),
        RuleRef(PushRuleKind.underride, '.m.rule.encrypted_room_one_to_one', [
          'notify',
          _sound,
        ]),
      ],
    ),
    NotificationCategory(
      id: 'group',
      title: 'Group messages',
      subtitle: 'New messages in rooms with more than two people',
      rules: [
        RuleRef(PushRuleKind.underride, '.m.rule.message'),
        RuleRef(PushRuleKind.underride, '.m.rule.encrypted'),
      ],
    ),
    NotificationCategory(
      id: 'notices',
      title: 'Bot messages',
      subtitle: 'Notices sent by bots and integrations',
      rules: [
        RuleRef(
          PushRuleKind.override,
          '.m.rule.suppress_notices',
          const [],
          true,
        ),
      ],
    ),
  ],
  'Mentions': [
    NotificationCategory(
      id: 'user_mention',
      title: 'Mentions of me',
      subtitle: 'When someone mentions your name or user ID',
      rules: [
        RuleRef(PushRuleKind.override, '.m.rule.is_user_mention', [
          'notify',
          _sound,
          _highlight,
        ]),
        RuleRef(PushRuleKind.override, '.m.rule.contains_display_name', [
          'notify',
          _sound,
          _highlight,
        ]),
        RuleRef(PushRuleKind.content, '.m.rule.contains_user_name', [
          'notify',
          _sound,
          _highlight,
        ]),
      ],
    ),
    NotificationCategory(
      id: 'room_mention',
      title: '@room mentions',
      subtitle: 'When someone notifies the whole room',
      rules: [
        RuleRef(PushRuleKind.override, '.m.rule.is_room_mention', [
          'notify',
          _highlight,
        ]),
        RuleRef(PushRuleKind.override, '.m.rule.roomnotif', [
          'notify',
          _highlight,
        ]),
      ],
    ),
  ],
  'Activity': [
    NotificationCategory(
      id: 'invite',
      title: 'Invites',
      subtitle: 'When you are invited to a room or chat',
      rules: [
        RuleRef(PushRuleKind.override, '.m.rule.invite_for_me', [
          'notify',
          _sound,
        ]),
      ],
    ),
    NotificationCategory(
      id: 'call',
      title: 'Calls',
      subtitle: 'Incoming voice and video calls',
      rules: [
        RuleRef(PushRuleKind.underride, '.m.rule.call', ['notify', _ring]),
        RuleRef(PushRuleKind.override, '.m.rule.room.call', ['notify', _ring]),
        RuleRef(PushRuleKind.override, '.org.matrix.msc3914.rule.room.call', [
          'notify',
          _ring,
        ]),
      ],
    ),
    NotificationCategory(
      id: 'poll',
      title: 'Polls',
      subtitle: 'When a poll starts or ends',
      rules: [
        for (final id in [
          '.m.rule.poll_start_one_to_one',
          '.m.rule.poll_start',
          '.m.rule.poll_end_one_to_one',
          '.m.rule.poll_end',
          '.org.matrix.msc3930.rule.poll_start_one_to_one',
          '.org.matrix.msc3930.rule.poll_start',
          '.org.matrix.msc3930.rule.poll_end_one_to_one',
          '.org.matrix.msc3930.rule.poll_end',
        ])
          RuleRef(PushRuleKind.underride, id, [
            'notify',
            if (id.endsWith('one_to_one')) _sound,
          ]),
      ],
    ),
    NotificationCategory(
      id: 'reaction',
      title: 'Reactions',
      subtitle: 'When someone reacts to a message (unencrypted rooms only)',
      rules: [RuleRef(PushRuleKind.override, '.m.rule.reaction')],
    ),
    NotificationCategory(
      id: 'member',
      title: 'Joins and leaves',
      subtitle: 'When people join, leave or change their name',
      rules: [RuleRef(PushRuleKind.override, '.m.rule.member_event')],
    ),
    NotificationCategory(
      id: 'tombstone',
      title: 'Room upgrades',
      subtitle: 'When a room you are in is replaced by a new version',
      rules: [
        RuleRef(PushRuleKind.override, '.m.rule.tombstone', [
          'notify',
          _highlight,
        ]),
      ],
    ),
    NotificationCategory(
      id: 'server_notice',
      title: 'Server notices',
      subtitle: 'Messages from your homeserver administrators',
      rules: [
        RuleRef(PushRuleKind.override, '.m.rule.server_notice', [
          'notify',
          _sound,
          _highlight,
        ]),
      ],
    ),
  ],
};

/// Actions for a user-added keyword rule.
final keywordActions = <Object?>['notify', _sound, _highlight];

extension PushRuleLookup on PushRuleSet {
  List<PushRule>? ofKind(PushRuleKind kind) => switch (kind) {
    PushRuleKind.override => this.override,
    PushRuleKind.content => content,
    PushRuleKind.room => room,
    PushRuleKind.sender => sender,
    PushRuleKind.underride => underride,
  };

  PushRule? find(RuleRef ref) {
    for (final rule in ofKind(ref.kind) ?? const <PushRule>[]) {
      if (rule.ruleId == ref.id) return rule;
    }
    return null;
  }

  /// Keyword rules the user added (content rules that aren't server defaults).
  List<PushRule> get keywordRules => [
    for (final rule in content ?? const <PushRule>[])
      if (!rule.ruleId.startsWith('.') && rule.pattern != null) rule,
  ];
}

bool _notifies(PushRule rule) => rule.actions.contains('notify');

/// Whether [ref]'s rule currently lets notifications through.
bool isRuleOn(PushRule rule, RuleRef ref) =>
    ref.inverted ? !rule.enabled : rule.enabled && _notifies(rule);

/// Whether [category] is on: any of its rules present on the server notifies.
bool? isCategoryOn(PushRuleSet rules, NotificationCategory category) {
  bool? on;
  for (final ref in category.rules) {
    final rule = rules.find(ref);
    if (rule == null) continue;
    if (isRuleOn(rule, ref)) return true;
    on = false;
  }
  return on; // null: the server has none of these rules.
}

/// Switches every rule of [category] that exists on the server on or off.
Future<void> setCategoryOn(
  Client client,
  NotificationCategory category,
  bool on,
) async {
  final rules = client.globalPushRules;
  if (rules == null) return;
  for (final ref in category.rules) {
    final rule = rules.find(ref);
    if (rule == null) continue;
    await setRuleOn(client, rule, ref, on);
  }
}

Future<void> setRuleOn(
  Client client,
  PushRule rule,
  RuleRef ref,
  bool on,
) async {
  if (ref.inverted) {
    if (rule.enabled == on) {
      await client.setPushRuleEnabled(ref.kind, ref.id, !on);
    }
    return;
  }
  if (on) {
    if (!_notifies(rule)) {
      await client.setPushRuleActions(ref.kind, ref.id, ref.onActions);
    }
    if (!rule.enabled) {
      await client.setPushRuleEnabled(ref.kind, ref.id, true);
    }
  } else if (rule.enabled && _notifies(rule)) {
    // Keep the rule enabled with no actions rather than disabling it: a
    // disabled rule lets events fall through to the next one (a disabled
    // DM rule would still notify via the group-message rule).
    await client.setPushRuleActions(ref.kind, ref.id, const []);
  }
}

/// Rule id for a keyword: the keyword itself, lowercased, spaces as `_`.
String keywordRuleId(String keyword) =>
    keyword.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '_');
