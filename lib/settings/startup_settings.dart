import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../home/spaces.dart';
import '../home/startup_prefs.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';
import 'setting_anchor.dart';

/// Settings › Startup: which space (and room) dampchat opens to. Saved on
/// this device. Tapping a notification always opens its room instead.
class StartupSettings extends StatefulWidget {
  final Client client;

  const StartupSettings({required this.client, super.key});

  @override
  State<StartupSettings> createState() => _StartupSettingsState();
}

class _StartupSettingsState extends State<StartupSettings> {
  StartupChoice? _choice;

  @override
  void initState() {
    super.initState();
    StartupPrefs.load(widget.client).then((c) {
      if (mounted) setState(() => _choice = c);
    });
  }

  Future<void> _set(StartupChoice? choice) async {
    if (choice == null) return;
    setState(() => _choice = choice);
    try {
      await StartupPrefs.save(widget.client, choice);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not save: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final choice = _choice;
    final spaces = widget.client.joinedSpaces
      ..sort(
        (a, b) => a.getLocalizedDisplayname().toLowerCase().compareTo(
          b.getLocalizedDisplayname().toLowerCase(),
        ),
      );
    // A space picked earlier and since left: still shown, so the choice
    // is visible (launch falls back to Home).
    final missing = switch (choice) {
      StartInSpace(:final spaceId?) when !spaces.any((s) => s.id == spaceId) =>
        spaceId,
      _ => null,
    };
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(backgroundColor: c.sidebar, title: const Text('Startup')),
      body: choice == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                SettingAnchor(
                  id: 'startup.open-to',
                  child: RadioGroup<StartupChoice>(
                    groupValue: choice,
                    onChanged: _set,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const _Heading('Open dampchat to'),
                        const RadioListTile<StartupChoice>(
                          value: StartWhereLeftOff(),
                          title: Text('Where I left off'),
                          subtitle: Text(
                            'The space and room you had open last time.',
                          ),
                        ),
                        const _Heading('Always open a space'),
                        const RadioListTile<StartupChoice>(
                          value: StartInSpace(null),
                          secondary: Icon(Icons.home_outlined),
                          title: Text('Home'),
                          subtitle: Text(
                            'Direct chats and rooms outside any space.',
                          ),
                        ),
                        for (final space in spaces)
                          RadioListTile<StartupChoice>(
                            value: StartInSpace(space.id),
                            secondary: MxcAvatar(
                              client: widget.client,
                              mxc: space.avatar,
                              name: space.getLocalizedDisplayname(),
                              size: 28,
                            ),
                            title: Text(space.getLocalizedDisplayname()),
                          ),
                        if (missing != null)
                          RadioListTile<StartupChoice>(
                            value: StartInSpace(missing),
                            title: const Text('A space you left'),
                            subtitle: const Text('Home opens instead.'),
                          ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Text(
                    'On wide windows the space’s last open room opens too. '
                    'Tapping a notification always opens its room instead.',
                    style: TextStyle(color: c.muted, fontSize: 13),
                  ),
                ),
              ],
            ),
    );
  }
}

class _Heading extends StatelessWidget {
  final String text;

  const _Heading(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        text,
        style: TextStyle(
          color: DampColors.of(context).accent,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
