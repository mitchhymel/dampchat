import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../formatting/links.dart';
import 'app_updater.dart';
import 'linux_desktop_entry.dart';

/// Asks whether to install [release] now, then shows the download.
Future<void> showUpdateDialog(BuildContext context, AppRelease release) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _UpdateDialog(release: release),
  );
}

class _UpdateDialog extends StatelessWidget {
  final AppRelease release;

  const _UpdateDialog({required this.release});

  @override
  Widget build(BuildContext context) {
    final updater = AppUpdater.instance;
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) {
        final working =
            updater.status == UpdateStatus.downloading ||
            updater.status == UpdateStatus.installing;
        final failed = updater.status == UpdateStatus.failed;
        return AlertDialog(
          title: Text('Update to dampchat ${release.version}?'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!working && !failed)
                  Text(
                    'Version ${release.label} is ready. dampchat will close, '
                    'install it and open again. It takes a few seconds.',
                  ),
                if (updater.status == UpdateStatus.downloading) ...[
                  const Text('Downloading…'),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(value: updater.progress),
                ],
                if (updater.status == UpdateStatus.installing) ...[
                  const Text('Installing. dampchat will reopen in a moment.'),
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                ],
                if (failed) Text(updater.error ?? "The update didn't install."),
              ],
            ),
          ),
          actions: working
              ? const []
              : [
                  if (!failed)
                    TextButton(
                      onPressed: () {
                        updater.skip(release);
                        Navigator.pop(context);
                      },
                      child: const Text('Skip this version'),
                    ),
                  TextButton(
                    onPressed: () =>
                        openLink(context, release.pageUrl.toString()),
                    child: const Text("What's new"),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(failed ? 'Close' : 'Later'),
                  ),
                  FilledButton(
                    onPressed: () =>
                        updater.install(release).catchError((Object _) {}),
                    child: Text(failed ? 'Try again' : 'Update now'),
                  ),
                ],
        );
      },
    );
  }
}

/// The Updates part of Settings › App info (Windows and Linux).
class UpdateSettingsTiles extends StatelessWidget {
  const UpdateSettingsTiles({super.key});

  @override
  Widget build(BuildContext context) {
    final updater = AppUpdater.instance;
    if (!updater.supported) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) {
        final release = updater.latest;
        final canInstall = updater.canInstall;
        final String subtitle;
        switch (updater.status) {
          case UpdateStatus.checking:
            subtitle = 'Checking…';
          case UpdateStatus.upToDate:
            subtitle = "You're on the newest version.";
          case UpdateStatus.available:
            subtitle = 'Version ${release!.label} is available.';
          case UpdateStatus.downloading:
            subtitle = 'Downloading the update…';
          case UpdateStatus.installing:
            subtitle = 'Installing…';
          case UpdateStatus.failed:
            subtitle = updater.error ?? "Couldn't check for updates.";
          case UpdateStatus.idle:
            subtitle = canInstall
                ? 'dampchat checks for new versions on GitHub.'
                : Platform.isLinux
                ? 'This copy isn\'t running from the dampchat AppImage, so '
                      'it can\'t update itself. Use the .AppImage from the '
                      'releases page.'
                : 'This copy wasn\'t installed with the dampchat installer, '
                      'so it can\'t update itself. Use the setup.exe from '
                      'the releases page.';
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Divider(),
            ListTile(
              leading: const Icon(Icons.system_update_alt),
              title: const Text('Updates'),
              subtitle: Text(subtitle),
              trailing: updater.status == UpdateStatus.available
                  ? FilledButton(
                      onPressed: canInstall
                          ? () => showUpdateDialog(context, release!)
                          : () =>
                                openLink(context, release!.pageUrl.toString()),
                      child: Text(canInstall ? 'Update' : 'Download'),
                    )
                  : OutlinedButton(
                      onPressed: updater.busy ? null : updater.check,
                      child: const Text('Check now'),
                    ),
            ),
            if (canInstall)
              SwitchListTile(
                secondary: const Icon(Icons.update),
                title: const Text('Check for updates automatically'),
                subtitle: const Text(
                  'Looks every few hours and asks before installing.',
                ),
                value: updater.autoCheck,
                onChanged: updater.setAutoCheck,
              ),
          ],
        );
      },
    );
  }
}

/// Settings › App info switch that keeps the AppImage in the Linux app
/// menu. Shown only when running from an AppImage.
class AppMenuEntryTile extends StatefulWidget {
  const AppMenuEntryTile({super.key});

  static bool get available => LinuxDesktopEntry.appImagePath != null;

  @override
  State<AppMenuEntryTile> createState() => _AppMenuEntryTileState();
}

class _AppMenuEntryTileState extends State<AppMenuEntryTile> {
  bool? _enabled;

  @override
  void initState() {
    super.initState();
    LinuxDesktopEntry.isEnabled().then((value) {
      if (mounted) setState(() => _enabled = value);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!AppMenuEntryTile.available) return const SizedBox.shrink();
    return SwitchListTile(
      secondary: const Icon(Icons.apps),
      title: const Text('Show in app menu'),
      subtitle: const Text(
        'Adds dampchat to your desktop\'s application menu, so you can '
        'launch and pin it. Follows the AppImage if you move it.',
      ),
      value: _enabled ?? true,
      onChanged: _enabled == null
          ? null
          : (value) async {
              setState(() => _enabled = value);
              await LinuxDesktopEntry.setEnabled(value);
            },
    );
  }
}
