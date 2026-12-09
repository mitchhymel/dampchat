import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../desktop/close_to_tray.dart';
import '../theme/dampchat_theme.dart';
import '../updates/update_ui.dart';
import 'setting_anchor.dart';

/// Settings › App info: the app's version and build number, and on
/// Windows the update check and close to system tray.
///
/// The version comes from `version:` in pubspec.yaml (bumped on every PR).
/// Release builds from GitHub Actions use the workflow run number as the
/// build number; local builds use the one in pubspec.yaml.
class AppInfoSettings extends StatelessWidget {
  const AppInfoSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(backgroundColor: c.sidebar, title: const Text('App info')),
      body: FutureBuilder<PackageInfo>(
        future: PackageInfo.fromPlatform(),
        builder: (context, snapshot) {
          final info = snapshot.data;
          if (info == null) {
            return snapshot.hasError
                ? const Center(child: Text("Couldn't read app info"))
                : const Center(child: CircularProgressIndicator());
          }
          final version = info.buildNumber.isEmpty
              ? info.version
              : '${info.version} (build ${info.buildNumber})';
          return ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              SettingAnchor(
                id: 'app-info.version',
                child: ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: const Text('Version'),
                  subtitle: SelectableText(version),
                  trailing: IconButton(
                    icon: const Icon(Icons.copy),
                    tooltip: 'Copy version',
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(text: 'dampchat $version'),
                      );
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Version copied')),
                      );
                    },
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.badge_outlined),
                title: const Text('App ID'),
                subtitle: SelectableText(
                  info.packageName.isEmpty ? 'Unknown' : info.packageName,
                ),
              ),
              SettingAnchor(
                id: 'app-info.updates',
                child: const UpdateSettingsTiles(),
              ),
              SettingAnchor(
                id: 'app-info.app-menu',
                child: const AppMenuEntryTile(),
              ),
              SettingAnchor(
                id: 'app-info.close-to-tray',
                child: const CloseToTrayTile(),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Windows: the close button hides dampchat to the system tray.
class CloseToTrayTile extends StatelessWidget {
  const CloseToTrayTile({super.key});

  @override
  Widget build(BuildContext context) {
    if (!CloseToTray.supported) return const SizedBox.shrink();
    return ValueListenableBuilder<bool>(
      valueListenable: CloseToTray.enabled,
      builder: (context, enabled, _) => SwitchListTile(
        secondary: const Icon(Icons.minimize),
        title: const Text('Close to system tray'),
        subtitle: const Text(
          'The close button hides dampchat to the system tray, where it '
          'keeps running and notifying you. Click the tray icon to open it '
          'again, or right-click it to quit.',
        ),
        value: enabled,
        onChanged: CloseToTray.setEnabled,
      ),
    );
  }
}
