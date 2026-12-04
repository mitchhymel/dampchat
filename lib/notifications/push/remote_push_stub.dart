import 'package:matrix/matrix.dart';

import '../local_notifier.dart';
import '../notification_prefs.dart';
import 'remote_push.dart';

RemotePush createRemotePush({
  required Client client,
  required NotificationPrefs prefs,
  required LocalNotifier notifier,
  required bool Function() isForeground,
}) => _NoRemotePush();

class _NoRemotePush extends RemotePush {
  _NoRemotePush() : super.base();
}
