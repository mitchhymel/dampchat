import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../notifications/notification_prefs.dart';
import '../notifications/push/remote_push.dart';
import '../theme/dampchat_theme.dart';

/// Settings › Notifications › Background push: which service wakes this
/// device while dampchat is closed. On Android that's Firebase or
/// UnifiedPush through a distributor app (ntfy, Sunup, or any other
/// installed one); elsewhere it's just a status line.
class PushProviderSettings extends StatefulWidget {
  final RemotePush push;
  final NotificationPrefs prefs;

  const PushProviderSettings({
    required this.push,
    required this.prefs,
    super.key,
  });

  @override
  State<PushProviderSettings> createState() => _PushProviderSettingsState();
}

class _PushProviderSettingsState extends State<PushProviderSettings>
    with WidgetsBindingObserver {
  List<String> _installed = const [];

  /// Shows the distributor list before UnifiedPush is chosen, when none is
  /// installed yet.
  bool _expandUnifiedPush = false;
  bool _busy = false;

  RemotePush get push => widget.push;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadDistributors();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Coming back from installing a distributor: show it straight away.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadDistributors();
  }

  Future<void> _loadDistributors() async {
    if (!push.canChooseProvider) return;
    try {
      final installed = await push.listDistributors();
      if (mounted) setState(() => _installed = installed);
    } catch (_) {}
  }

  Future<void> _run(Future<void> Function() change) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await change();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _chooseUnifiedPush() {
    if (push.provider == PushProvider.unifiedPush) return;
    // Use the one picked before if it's still there, then ntfy, Sunup, or
    // whatever else is installed.
    final preferred = [
      ?push.distributor,
      for (final d in recommendedDistributors) d.packageName,
      ..._installed,
    ].where(_installed.contains).firstOrNull;
    if (preferred == null) {
      setState(() => _expandUnifiedPush = true);
      return;
    }
    _run(() => push.useUnifiedPush(preferred));
  }

  String _status() {
    if (!widget.prefs.showOnDevice) return 'Off on this device';
    final error = push.error;
    if (error != null) return error;
    final provider = push.provider;
    if (provider == null) {
      return push.canChooseProvider
          ? 'Off: choose how pushes reach this device below'
          : push.firebaseUnavailableReason ?? 'Off';
    }
    final via = switch (provider) {
      PushProvider.firebase => 'Firebase',
      PushProvider.unifiedPush =>
        push.distributor == null
            ? 'UnifiedPush'
            : '${distributorName(push.distributor!)} (UnifiedPush)',
    };
    return widget.prefs.pushEndpoint == null
        ? 'Registering with $via…'
        : 'On, via $via';
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final enabled = widget.prefs.showOnDevice && !_busy;
    final provider = push.provider;
    final status = ListTile(
      enabled: widget.prefs.showOnDevice,
      leading: const Icon(Icons.cloud_outlined),
      title: const Text('Background push'),
      subtitle: Text(
        _status(),
        style: push.error != null && widget.prefs.showOnDevice
            ? TextStyle(color: c.danger)
            : null,
      ),
      trailing: _busy
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : null,
    );
    if (!push.canChooseProvider) return status;

    final firebaseReason = push.firebaseUnavailableReason;
    final showDistributors =
        provider == PushProvider.unifiedPush || _expandUnifiedPush;
    final others = _installed.where(
      (d) => !recommendedDistributors.any((r) => r.packageName == d),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        status,
        _Choice(
          selected: provider == PushProvider.firebase,
          enabled: enabled && firebaseReason == null,
          title: 'Firebase (Google)',
          subtitle:
              firebaseReason ??
              'Delivered through Google Play services. Nothing to install.',
          onTap: () => _run(push.useFirebase),
        ),
        _Choice(
          selected: provider == PushProvider.unifiedPush,
          enabled: enabled,
          title: 'UnifiedPush',
          subtitle:
              'Delivered by a distributor app you choose. No Google '
              'services needed.',
          onTap: _chooseUnifiedPush,
        ),
        if (showDistributors) ...[
          for (final d in recommendedDistributors)
            _installed.contains(d.packageName)
                ? _Choice(
                    indent: true,
                    selected: push.distributor == d.packageName,
                    enabled: enabled,
                    title: d.name,
                    subtitle: [d.description, ?d.setupHint].join('. '),
                    onTap: () => _run(() => push.useUnifiedPush(d.packageName)),
                  )
                : _NotInstalled(distributor: d),
          for (final d in others)
            _Choice(
              indent: true,
              selected: push.distributor == d,
              enabled: enabled,
              title: distributorName(d),
              subtitle: 'Installed UnifiedPush distributor',
              onTap: () => _run(() => push.useUnifiedPush(d)),
            ),
          if (_installed.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(72, 4, 16, 8),
              child: Text(
                'Install a distributor, open it once, then come back and '
                'pick it here.',
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
            ),
        ],
      ],
    );
  }
}

/// A radio-style row. Plain icons rather than Radio widgets, so a disabled
/// row can still explain itself in its subtitle.
class _Choice extends StatelessWidget {
  final bool selected;
  final bool enabled;
  final bool indent;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _Choice({
    required this.selected,
    required this.enabled,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.indent = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return ListTile(
      enabled: enabled,
      contentPadding: EdgeInsets.only(left: indent ? 56 : 16, right: 16),
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
        color: selected && enabled ? c.accent : null,
      ),
      title: Text(title),
      subtitle: Text(subtitle),
      onTap: selected ? null : onTap,
    );
  }
}

class _NotInstalled extends StatelessWidget {
  final KnownDistributor distributor;

  const _NotInstalled({required this.distributor});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(56, 4, 16, 4),
      child: Row(
        children: [
          Icon(Icons.download_outlined, color: c.muted),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(distributor.name),
                Text(
                  'Not installed. ${distributor.description}',
                  style: TextStyle(color: c.muted, fontSize: 13),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final link in distributor.installLinks)
                      TextButton(
                        onPressed: () => launchUrl(
                          Uri.parse(link.url),
                          mode: LaunchMode.externalApplication,
                        ),
                        child: Text('Get it on ${link.label}'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
