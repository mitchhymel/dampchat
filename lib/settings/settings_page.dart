import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../encryption/encryption_page.dart';
import '../formatting/links.dart';
import '../shortcuts/shortcuts_help.dart';
import '../theme/dampchat_theme.dart';
import 'account_management.dart';
import 'app_info_settings.dart';
import 'appearance_settings.dart';
import 'media_settings.dart';
import 'notification_settings.dart';
import 'privacy_settings.dart';
import 'reaction_settings.dart';

/// One entry in the settings sidebar. Add new parts of Settings here: each
/// section is a full page (usually a Scaffold with its own AppBar), shown
/// beside the sidebar on wide screens and pushed on its own on phones.
class SettingsSection {
  final String id;
  final String title;
  final IconData icon;
  final Widget Function(Client client) builder;

  const SettingsSection({
    required this.id,
    required this.title,
    required this.icon,
    required this.builder,
  });
}

final settingsSections = <SettingsSection>[
  SettingsSection(
    id: 'notifications',
    title: 'Notifications',
    icon: Icons.notifications_outlined,
    builder: (client) => NotificationSettings(client: client),
  ),
  SettingsSection(
    id: 'appearance',
    title: 'Appearance',
    icon: Icons.palette_outlined,
    builder: (client) => AppearanceSettings(client: client),
  ),
  SettingsSection(
    id: 'reactions',
    title: 'Reactions',
    icon: Icons.add_reaction_outlined,
    builder: (client) => ReactionSettings(client: client),
  ),
  SettingsSection(
    id: 'media',
    title: 'Media',
    icon: Icons.perm_media_outlined,
    builder: (client) => MediaSettings(client: client),
  ),
  SettingsSection(
    id: 'privacy',
    title: 'Privacy',
    icon: Icons.visibility_outlined,
    builder: (client) => PrivacySettings(client: client),
  ),
  SettingsSection(
    id: 'encryption',
    title: 'Encryption',
    icon: Icons.lock_outline,
    builder: (client) => EncryptionPage(client: client),
  ),
  SettingsSection(
    id: 'app-info',
    title: 'App info',
    icon: Icons.info_outline,
    builder: (_) => const AppInfoSettings(),
  ),
];

const _wideWidth = 700.0;

/// User settings: a sidebar of sections and the selected section's page.
class SettingsPage extends StatefulWidget {
  final Client client;
  final String initialSection;

  const SettingsPage({
    required this.client,
    this.initialSection = 'notifications',
    super.key,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late String _selected = widget.initialSection;

  // Looked up up front so tapping the link opens it right away (browsers
  // block popups opened long after the tap).
  late final Future<Uri> _accountUri;

  @override
  void initState() {
    super.initState();
    _accountUri = accountManagementUri(widget.client);
  }

  SettingsSection get _section => settingsSections.firstWhere(
    (s) => s.id == _selected,
    orElse: () => settingsSections.first,
  );

  Future<void> _signOut() async {
    final c = DampColors.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          'Make sure your encryption keys are backed up (Settings › '
          'Encryption), or you may lose access to encrypted messages.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Sign out', style: TextStyle(color: c.danger)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    await widget.client.logout();
  }

  Future<void> _manageAccount() async {
    final uri = await _accountUri;
    if (!mounted) return;
    await openLink(context, uri.toString());
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= _wideWidth;
        final nav = _SettingsNav(
          selected: wide ? _selected : null,
          onSelect: (section) {
            if (wide) {
              setState(() => _selected = section.id);
            } else {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => section.builder(widget.client),
                ),
              );
            }
          },
          onManageAccount: _manageAccount,
          onSignOut: _signOut,
        );
        if (!wide) {
          return Scaffold(
            appBar: AppBar(title: const Text('Settings')),
            body: nav,
          );
        }
        final c = DampColors.of(context);
        return Scaffold(
          body: Row(
            children: [
              SizedBox(
                width: 240,
                child: ColoredBox(
                  color: c.sidebar,
                  child: SafeArea(
                    right: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                          child: IconButton(
                            tooltip: 'Close settings',
                            icon: Icon(Icons.close, color: c.muted),
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ),
                        Expanded(child: nav),
                      ],
                    ),
                  ),
                ),
              ),
              VerticalDivider(width: 1, color: c.divider),
              Expanded(
                // Each section gets its own navigator so its AppBar shows
                // no back arrow (the sidebar has the close button) and any
                // page it opens stays inside the pane.
                child: Navigator(
                  key: ValueKey(_selected),
                  onGenerateRoute: (_) => MaterialPageRoute(
                    builder: (_) => _section.builder(widget.client),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

bool get _touchFirst =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

class _SettingsNav extends StatelessWidget {
  final String? selected;
  final ValueChanged<SettingsSection> onSelect;
  final VoidCallback onManageAccount;
  final VoidCallback onSignOut;

  const _SettingsNav({
    required this.selected,
    required this.onSelect,
    required this.onManageAccount,
    required this.onSignOut,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: Text(
            'USER SETTINGS',
            style: TextStyle(
              color: c.muted,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
        ),
        for (final section in settingsSections)
          _NavTile(
            icon: section.icon,
            title: section.title,
            selected: section.id == selected,
            onTap: () => onSelect(section),
          ),
        // Phones and tablets rarely have a keyboard attached.
        if (!_touchFirst)
          _NavTile(
            icon: Icons.keyboard_outlined,
            title: 'Keyboard shortcuts',
            selected: false,
            onTap: () => showShortcutsHelp(context),
          ),
        Divider(color: c.selected, height: 24, indent: 12, endIndent: 12),
        _NavTile(
          icon: Icons.manage_accounts_outlined,
          title: 'Manage account and devices',
          trailing: Icons.open_in_new,
          onTap: onManageAccount,
        ),
        _NavTile(
          icon: Icons.logout,
          title: 'Sign out',
          color: c.danger,
          onTap: onSignOut,
        ),
      ],
    );
  }
}

class _NavTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final bool selected;
  final Color? color;
  final IconData? trailing;
  final VoidCallback onTap;

  const _NavTile({
    required this.icon,
    required this.title,
    required this.onTap,
    this.selected = false,
    this.color,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final fg = color ?? (selected ? c.text : c.muted);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: selected ? c.selected : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          hoverColor: c.hover,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(icon, size: 20, color: fg),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      color: fg,
                      fontSize: 15,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
                if (trailing != null) Icon(trailing, size: 16, color: fg),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
