// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

// ignore_for_file: experimental_member_use
import 'i18n.dart';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/artist_images.dart';
import 'data/database.dart';
import 'data/filters.dart';
import 'data/library.dart';
import 'data/playlists.dart';
import 'data/search_history.dart';
import 'data/smart.dart';
import 'data/sorting.dart';
import 'jam/host.dart';
import 'lyrics/store.dart';
import 'player/browse.dart';
import 'player/handler.dart';
import 'player/silence.dart';
import 'player/widget.dart';
import 'podcasts/podcasts.dart';
import 'radio/stations.dart';
import 'spoken/spoken.dart';
import 'tags/annotations.dart';
import 'tags/autobackup.dart';
import 'tags/settings.dart';
import 'ui/common.dart';
import 'ui/navigation.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(
      ['Phalène Music'],
      '''
Copyright (C) 2026 Lepidopterae1201

This program is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License version 3 as published by the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY.

Source code and full text: https://github.com/Lepidopterae1201/retro-flutter/blob/main/LICENSE

The Cast support on Android uses Google Play Services, which are not free software and have their own terms.''',
    );
  });
  WidgetsFlutterBinding.ensureInitialized();
  final preferences = await SharedPreferences.getInstance();
  chosenLanguage = preferences.getString(languageKey);
  final handler = await AudioService.init(
    builder: Handler.new,
    config: AudioServiceConfig(
      androidNotificationChannelId: 'dev.lepidopterae.retro_phalene.audio',
      androidNotificationChannelName: tr('Lecture'),
    ),
  );
  handler.effects.load(preferences);
  handler.silencer = Silencer(
    File(
      p.join((await getApplicationDocumentsDirectory()).path, 'silences.json'),
    ),
    await getTemporaryDirectory(),
  );
  final session = await AudioSession.instance;
  await session.configure(const AudioSessionConfiguration.music());
  const outputs = {
    AudioDeviceType.bluetoothA2dp,
    AudioDeviceType.wiredHeadphones,
    AudioDeviceType.wiredHeadset,
    AudioDeviceType.usbAudio,
  };
  session.devicesChangedEventStream.listen((change) {
    final connected = change.devicesAdded.any(
      (d) => d.isOutput && outputs.contains(d.type),
    );
    if (connected &&
        handler.resumeOnDevice.value &&
        !handler.player.playing &&
        handler.station == null &&
        handler.queue.value.isNotEmpty) {
      handler.play();
    }
  });
  final documents = await getApplicationDocumentsDirectory();
  // iOS only shows the application its own folder; Android shares the device's.
  final database = AppDatabase();
  final annotations = Annotations(database, documents.path);
  handler.onListen = (item) {
    // Songs of Jam guests are gone afterwards: they are not counted.
    if (isGuestSong(item.id)) return;
    annotations.addListen(
      item.id,
      title: item.title,
      artist: item.artist ?? '',
      durationMs: item.duration?.inMilliseconds ?? 0,
    );
  };
  final library = Library(
    database,
    annotations: annotations,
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
  final spoken = Spoken(preferences, documents.path);
  handler.spoken = spoken;
  final app = App(
    library,
    handler,
    Navigation(preferences),
    Accent(preferences),
    Filters(preferences),
    PlaylistStore(database, documents.path),
    SearchHistory(preferences),
    annotations,
    ArtistSettings(preferences),
    ArtistImages(
      Directory(p.join(documents.path, 'artist_images')),
      preferences,
    ),
    LyricsStore(Directory(p.join(documents.path, 'lyrics'))),
    documents.path,
    Favourites(preferences),
    spoken,
    Sorting(preferences),
    SmartStore(preferences),
    AutoBackup(preferences),
    Podcasts(preferences, documents.path),
  );
  handler.mixAllowed = () => app.cast.device == null && app.jam.session == null;
  connectBrowser(app, handler);
  connectWidget(handler);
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
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([app.theme, app.theme.mode, language]),
    builder: (context, _) => MaterialApp(
      // Date pickers included.
      locale: Locale(english ? 'en' : 'fr'),
      supportedLocales: const [Locale('fr'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      title: 'Phalène Music',
      theme: Accent.of(app.theme.value, Brightness.light),
      darkTheme: Accent.of(app.theme.value, Brightness.dark),
      themeMode: app.theme.mode.value,
      // Everything is rebuilt when the language changes.
      home: Shell(key: ValueKey(language.value), app),
    ),
  );
}
