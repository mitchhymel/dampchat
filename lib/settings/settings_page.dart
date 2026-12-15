import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../encryption/encryption_page.dart';
import '../formatting/links.dart';
import '../messages/drafts.dart';
import '../profile/profile_page.dart';
import '../shortcuts/shortcut_bindings.dart';
import '../shortcuts/shortcut_settings.dart';
import '../theme/dampchat_theme.dart';
import 'account_management.dart';
import 'app_info_settings.dart';
import 'diagnostics_settings.dart';
import 'gesture_settings.dart';
import 'call_settings.dart';
import 'appearance_settings.dart';
import 'media_settings.dart';
import 'notification_settings.dart';
import 'privacy_settings.dart';
import 'reaction_settings.dart';
import 'search_settings.dart';
import 'setting_anchor.dart';
import 'settings_registry.dart';
import 'settings_search.dart';
import 'startup_settings.dart';
import '../widgets/hover_ink.dart';

/// One entry in the settings sidebar. Add new parts of Settings here: each
/// section is a full page (usually a Scaffold with its own AppBar), shown
/// beside the sidebar on wide screens and pushed on its own on phones.
class SettingsSection {
  final String id;
  final String title;
  final IconData icon;
  final Widget Function(Client client) builder;

  /// False hides it, for sections only some devices need.
  final bool Function()? available;

  const SettingsSection({
    required this.id,
    required this.title,
    required this.icon,
    required this.builder,
    this.available,
  });

  bool get isAvailable => available?.call() ?? true;
}

final settingsSections = <SettingsSection>[
  SettingsSection(
    id: 'profile',
    title: 'Profile',
    icon: Icons.account_circle_outlined,
    builder: (client) => ProfilePage(client: client),
  ),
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
    id: 'startup',
    title: 'Startup',
    icon: Icons.rocket_launch_outlined,
    builder: (client) => StartupSettings(client: client),
  ),
  SettingsSection(
    id: 'reactions',
    title: 'Reactions',
    icon: Icons.add_reaction_outlined,
    builder: (client) => ReactionSettings(client: client),
  ),
  SettingsSection(
    id: 'gestures',
    title: 'Gestures',
    icon: Icons.touch_app_outlined,
    builder: (client) => GestureSettings(client: client),
  ),
  SettingsSection(
    id: 'shortcuts',
    title: 'Keyboard shortcuts',
    icon: Icons.keyboard_outlined,
    builder: (_) => const ShortcutSettings(),
    // Phones and tablets rarely have a keyboard attached.
    available: () => !_touchFirst,
  ),
  SettingsSection(
    id: 'media',
    title: 'Media',
    icon: Icons.perm_media_outlined,
    builder: (client) => MediaSettings(client: client),
  ),
  SettingsSection(
    id: 'calls',
    title: 'Voice & video',
    icon: Icons.videocam_outlined,
    builder: (_) => const CallSettings(),
  ),
  SettingsSection(
    id: 'privacy',
    title: 'Privacy',
    icon: Icons.visibility_outlined,
    builder: (client) => PrivacySettings(client: client),
  ),
  SettingsSection(
    id: 'search',
    title: 'Search',
    icon: Icons.manage_search,
    builder: (client) => SearchSettings(client: client),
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
  SettingsSection(
    id: 'diagnostics',
    title: 'Diagnostics',
    icon: Icons.bug_report_outlined,
    builder: (_) => const DiagnosticsSettings(),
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

  /// The setting search last jumped to, flashed in the section pane.
  String? _highlight;
  int _highlightToken = 0;

  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'settings search');

  // Looked up up front so tapping the link opens it right away (browsers
  // block popups opened long after the tap).
  late final Future<Uri> _accountUri;

  @override
  void initState() {
    super.initState();
    _accountUri = accountManagementUri(widget.client);
    _search.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  String _lastQuery = '';

  void _onSearchChanged() {
    if (_search.text == _lastQuery) return; // Only the cursor moved.
    _lastQuery = _search.text;
    setState(() {});
  }

  static final _sectionTitles = {
    for (final s in settingsSections) s.id: s.title,
  };

  List<SettingMatch> get _results =>
      searchSettings(_search.text, sectionTitles: _sectionTitles);

  /// Opens the section a search result is in and flashes the setting.
  void _openResult(SettingEntry entry, {required bool wide}) {
    switch (entry.section) {
      case SettingsAction.manageAccount:
        _manageAccount();
        return;
      case SettingsAction.signOut:
        _signOut();
        return;
    }
    final section = settingsSections.firstWhere(
      (s) => s.id == entry.section,
      orElse: () => settingsSections.first,
    );
    if (wide) {
      setState(() {
        _selected = section.id;
        _highlight = entry.id;
        _highlightToken++;
      });
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => SettingsHighlight(
            target: entry.id,
            token: ++_highlightToken,
            child: section.builder(widget.client),
          ),
        ),
      );
    }
  }

  /// Ctrl/⌘+F focuses the search field; Esc in it clears the search.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    if (ShortcutBindings.instance.matches(
      ShortcutAction.settingsSearch,
      event,
      keyboard,
    )) {
      _searchFocus.requestFocus();
      _search.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _search.text.length,
      );
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape &&
        _searchFocus.hasFocus &&
        _search.text.isNotEmpty) {
      _search.clear();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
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
    await DraftStore.forget(widget.client);
    await widget.client.logout();
  }

  Future<void> _manageAccount() async {
    final uri = await _accountUri;
    if (!mounted) return;
    await openLink(context, uri.toString());
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      onKeyEvent: _onKey,
      child: LayoutBuilder(builder: _buildLayout),
    );
  }

  Widget _buildLayout(BuildContext context, BoxConstraints constraints) {
    final wide = constraints.maxWidth >= _wideWidth;
    final query = _search.text.trim();
    final nav = _SettingsNav(
      search: _SearchField(
        controller: _search,
        focusNode: _searchFocus,
        // Like Ctrl+, in code editors: on a desktop window, start typing.
        autofocus: wide && !_touchFirst,
        onSubmitted: () {
          final results = _results;
          if (results.isNotEmpty) {
            _openResult(results.first.entry, wide: wide);
          }
        },
      ),
      results: query.isEmpty ? null : _results,
      activeResult: wide ? _highlight : null,
      onResult: (e) => _openResult(e, wide: wide),
      selected: wide ? _selected : null,
      onSelect: (section) {
        if (wide) {
          setState(() {
            _selected = section.id;
            _highlight = null;
          });
        } else {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => section.builder(widget.client)),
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
            // A new search jump starts the section afresh, so the
            // setting is on its first page, not under a page opened
            // from it.
            child: SettingsHighlight(
              target: _highlight,
              token: _highlightToken,
              child: Navigator(
                key: ValueKey('$_selected#$_highlightToken'),
                onGenerateRoute: (_) => MaterialPageRoute(
                  builder: (_) => _section.builder(widget.client),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

bool get _touchFirst =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

class _SettingsNav extends StatelessWidget {
  final Widget search;

  /// Search results, or null to show the sections.
  final List<SettingMatch>? results;
  final String? activeResult;
  final ValueChanged<SettingEntry> onResult;
  final String? selected;
  final ValueChanged<SettingsSection> onSelect;
  final VoidCallback onManageAccount;
  final VoidCallback onSignOut;

  const _SettingsNav({
    required this.search,
    required this.results,
    required this.activeResult,
    required this.onResult,
    required this.selected,
    required this.onSelect,
    required this.onManageAccount,
    required this.onSignOut,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(8, 8, 8, 0), child: search),
        Expanded(
          child: results != null
              ? _SearchResults(
                  results: results!,
                  active: activeResult,
                  onTap: onResult,
                )
              : ListView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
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
                      if (section.isAvailable)
                        _NavTile(
                          icon: section.icon,
                          title: section.title,
                          selected: section.id == selected,
                          onTap: () => onSelect(section),
                        ),
                    Divider(
                      color: c.selected,
                      height: 24,
                      indent: 12,
                      endIndent: 12,
                    ),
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
                ),
        ),
      ],
    );
  }
}

class _SearchField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool autofocus;
  final VoidCallback onSubmitted;

  const _SearchField({
    required this.controller,
    required this.focusNode,
    required this.autofocus,
    required this.onSubmitted,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return TextField(
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      textInputAction: TextInputAction.search,
      onSubmitted: (_) {
        onSubmitted();
        // Keep typing after Enter on desktop.
        focusNode.requestFocus();
      },
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: c.input,
        hintText: 'Search settings',
        prefixIcon: Icon(Icons.search, size: 20, color: c.muted),
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) => value.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: 'Clear search',
                  icon: Icon(Icons.close, size: 18, color: c.muted),
                  onPressed: controller.clear,
                ),
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

/// Settings matching the search, each with where it lives.
class _SearchResults extends StatelessWidget {
  final List<SettingMatch> results;
  final String? active;
  final ValueChanged<SettingEntry> onTap;

  const _SearchResults({
    required this.results,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    if (results.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
        child: Text(
          'No settings match. Try another word, like "dark", "sound" or '
          '"font".',
          style: TextStyle(color: c.muted, fontSize: 13),
        ),
      );
    }
    final sections = {for (final s in settingsSections) s.id: s};
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      itemCount: results.length,
      itemBuilder: (context, i) {
        final e = results[i].entry;
        final section = sections[e.section];
        final where = [?section?.title, ?e.group].join(' › ');
        final selected = e.id == active;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: Material(
            color: selected ? c.selected : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            child: InkWell(
              mouseCursor: clickCursor,
              borderRadius: BorderRadius.circular(6),
              hoverColor: c.hover,
              onTap: () => onTap(e),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(
                        section?.icon ?? _actionIcon(e.section),
                        size: 18,
                        color: e.section == SettingsAction.signOut
                            ? c.danger
                            : c.muted,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            e.title,
                            style: TextStyle(
                              color: e.section == SettingsAction.signOut
                                  ? c.danger
                                  : c.text,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (where.isNotEmpty)
                            Text(
                              where,
                              style: TextStyle(color: c.accent, fontSize: 12),
                            ),
                          if (e.description.isNotEmpty)
                            Text(
                              e.description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: c.muted, fontSize: 12),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  static IconData _actionIcon(String id) => switch (id) {
    SettingsAction.manageAccount => Icons.manage_accounts_outlined,
    SettingsAction.signOut => Icons.logout,
    _ => Icons.settings_outlined,
  };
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
          mouseCursor: clickCursor,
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
