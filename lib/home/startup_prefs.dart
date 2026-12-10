import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where dampchat opens on launch (Settings › Startup), per device and per
/// account since space ids belong to one account.
///
/// Stored in SharedPreferences as `home.startSpace.<userId>`: missing means
/// "where I left off" (the default), an empty string means Home, anything
/// else is a space id.
sealed class StartupChoice {
  const StartupChoice();
}

/// Reopen the space and room that were open when the app last closed.
final class StartWhereLeftOff extends StartupChoice {
  const StartWhereLeftOff();

  @override
  bool operator ==(Object other) => other is StartWhereLeftOff;

  @override
  int get hashCode => 0;
}

/// Always open [spaceId] (null = Home).
final class StartInSpace extends StartupChoice {
  final String? spaceId;
  const StartInSpace(this.spaceId);

  @override
  bool operator ==(Object other) =>
      other is StartInSpace && other.spaceId == spaceId;

  @override
  int get hashCode => spaceId.hashCode;
}

abstract final class StartupPrefs {
  static String _key(String userId) => 'home.startSpace.$userId';

  static StartupChoice decode(String? stored) => switch (stored) {
    null => const StartWhereLeftOff(),
    '' => const StartInSpace(null),
    final id => StartInSpace(id),
  };

  static String? encode(StartupChoice choice) => switch (choice) {
    StartWhereLeftOff() => null,
    StartInSpace(:final spaceId) => spaceId ?? '',
  };

  static Future<StartupChoice> load(Client client) async {
    final userId = client.userID;
    if (userId == null) return const StartWhereLeftOff();
    try {
      return decode(await SharedPreferencesAsync().getString(_key(userId)));
    } catch (e, s) {
      Logs().w('Could not read the startup space', e, s);
      return const StartWhereLeftOff();
    }
  }

  static Future<void> save(Client client, StartupChoice choice) async {
    final userId = client.userID;
    if (userId == null) return;
    final store = SharedPreferencesAsync();
    final value = encode(choice);
    if (value == null) {
      await store.remove(_key(userId));
    } else {
      await store.setString(_key(userId), value);
    }
  }
}
