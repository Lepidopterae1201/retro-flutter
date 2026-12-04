import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/database.dart';
import 'data/filters.dart';
import 'data/library.dart';
import 'player/handler.dart';
import 'ui/common.dart';
import 'ui/navigation.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final handler = await AudioService.init(
    builder: Handler.new,
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'dev.lepidopterae.retro_phalene.audio',
      androidNotificationChannelName: 'Lecture',
    ),
  );
  await (await AudioSession.instance).configure(
    const AudioSessionConfiguration.music(),
  );
  final preferences = await SharedPreferences.getInstance();
  final documents = await getApplicationDocumentsDirectory();
  // iOS only shows the application its own folder; Android shares the device's.
  final library = Library(
    AppDatabase(),
    roots: [
      documents.path,
      if (Platform.isAndroid) ...[
        '/storage/emulated/0/Music',
        '/storage/emulated/0/Download',
        '/storage/emulated/0/Podcasts',
        '/storage/emulated/0/Audiobooks',
      ],
    ],
    importFolder: Directory(p.join(documents.path, 'music')),
  );
  final app = App(
    library,
    handler,
    Navigation(preferences),
    Accent(preferences),
    Filters(preferences),
  );
  runApp(PhaleneApp(app));
  if (Platform.isAndroid) {
    // The first covers Android 13 and later, the second the older ones.
    await [Permission.audio, Permission.storage].request();
  }
  await handler.restore();
  await library.rescan();
}

class PhaleneApp extends StatelessWidget {
  const PhaleneApp(this.app, {super.key});

  final App app;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: app.theme,
    builder: (context, accent, _) => MaterialApp(
      title: 'Retro Phalène',
      theme: Accent.of(accent, Brightness.light),
      darkTheme: Accent.of(accent, Brightness.dark),
      home: Shell(app),
    ),
  );
}
