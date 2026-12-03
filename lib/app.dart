import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'pages/login_page.dart';
import 'pages/room_list_page.dart';

class DampchatApp extends StatelessWidget {
  final Client client;

  const DampchatApp({required this.client, super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'dampchat',
      theme: ThemeData(colorSchemeSeed: Colors.teal),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
      ),
      // Swap between login and the room list whenever the login state changes.
      home: StreamBuilder(
        stream: client.onLoginStateChanged.stream,
        builder: (context, _) => client.isLogged()
            ? RoomListPage(client: client)
            : LoginPage(client: client),
      ),
    );
  }
}
