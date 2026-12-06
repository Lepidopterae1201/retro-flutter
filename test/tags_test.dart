// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:retro_phalene/lyrics/store.dart';
import 'package:retro_phalene/radio/stations.dart';
import 'package:retro_phalene/spoken/spoken.dart';
import 'package:retro_phalene/data/artist_images.dart';
import 'package:retro_phalene/data/database.dart';
import 'package:retro_phalene/data/playlists.dart';
import 'package:retro_phalene/tags/annotations.dart';
import 'package:retro_phalene/tags/backup.dart';
import 'package:retro_phalene/tags/export.dart';
import 'package:retro_phalene/tags/logic.dart';
import 'package:retro_phalene/tags/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeWatch extends Fake implements Stopwatch {
  @override
  Duration elapsed = Duration.zero;
  @override
  void start() {}
  @override
  void stop() {}
  @override
  void reset() => elapsed = Duration.zero;
}

Song song(String path, [String artist = '']) => Song(
  id: path.hashCode,
  path: path,
  title: path,
  artist: artist,
  album: '',
  albumArtist: '',
  genre: '',
  track: 0,
  disc: 0,
  durationMs: 1000,
  year: 0,
  size: 0,
  modified: 0,
  added: DateTime(2026),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('artists: default separator, overrides and feat', () {
    expect(artistsOf('Bigflo & Oli', 'Song'), ['Bigflo', 'Oli']);
    expect(artistsOf('R3HAB, Inna & Sash!', 'Song'), ['R3HAB, Inna', 'Sash!']);
    const overrides = {'R3HAB, Inna & Sash!': '& ,', 'Simon & Garfunkel': ''};
    expect(artistsOf('R3HAB, Inna & Sash!', 'S', '&', overrides), [
      'R3HAB',
      'Inna',
      'Sash!',
    ]);
    expect(artistsOf('Simon & Garfunkel', 'S', '&', overrides), [
      'Simon & Garfunkel',
    ]);
    expect(artistsOf('Jonathan Young', 'Theme (feat. Caleb Hyles)'), [
      'Jonathan Young',
      'Caleb Hyles',
    ]);
    expect(artistsOf('A', 'Blue [feat. Travis Carte & Toxic]'), [
      'A',
      'Travis Carte',
      'Toxic',
    ]);
    expect(artistsOf('A', 'Song ft. B - Remix'), ['A', 'B']);
    expect(artistsOf('A', 'A feat of strength'), ['A']);
    expect(artistsOf('A feat. B', 'Song (feat. B)'), ['A', 'B']);
    expect(artistsOf('A (ft. B)', 'Song'), ['A', 'B']);
    expect(split('Alex x Max', 'x'), ['Alex', 'Max']);
  });

  test('marker times', () {
    expect(formatMarker(3723000), '01:02:03');
    expect(parseMarker('01:02:03'), 3723000);
    expect(parseMarker('1:30'), 90000);
    for (final bad in ['1:75', 'abc', '-5', '1:2:3:4']) {
      expect(parseMarker(bad), isNull);
    }
  });

  test('a listen counts once, after half or four minutes', () {
    bool counts(int played, int total) => isSignificant(
      Duration(milliseconds: played),
      Duration(milliseconds: total),
    );
    expect(counts(49999, 100000), isFalse);
    expect(counts(50000, 100000), isTrue);
    expect(counts(240000, 3600000), isTrue);
    expect(counts(0, 0), isFalse);

    final heard = <String>[];
    final watch = FakeWatch();
    final counter = ListenCounter<String>(heard.add, watch);
    counter.begin('a', const Duration(seconds: 10));
    watch.elapsed = const Duration(seconds: 6);
    counter.check();
    counter.playing(false);
    counter.begin('b', const Duration(seconds: 10));
    counter.begin('c', Duration.zero);
    expect(heard, ['a']);
  });

  test('rankings and a timeline with its empty days', () {
    expect(top(['a', 'b', 'b']), [('b', 2), ('a', 1)]);
    final days = timeline(
      [DateTime(2026, 3, 4, 15)],
      DateTime(2026, 3, 1, 12),
      DateTime(2026, 3, 4, 20),
      byMonth: false,
    );
    expect(days.map((d) => d.$2), [0, 0, 0, 1]);
  });

  group('with a database', () {
    late AppDatabase database;
    late Annotations annotations;
    setUp(() {
      database = AppDatabase(NativeDatabase.memory());
      annotations = Annotations(database, '/home');
    });
    tearDown(() => database.close());

    test('tags ignore accents and are found with comments', () async {
      await annotations.addTag('Été', ['/m/a']);
      await annotations.addTag('ete', ['/m/a', '/home/b']);
      await annotations.addComment(['/m/c'], 'Très calme');
      expect((await annotations.watchTags().first).single.name, 'Été');
      expect(await annotations.matching('ETE'), {'/m/a', '/home/b'});
      expect(await annotations.matching('calme'), {'/m/c'});
      await annotations.moved('/m/a', '/m/z');
      expect(await annotations.matching('ete'), {'/m/z', '/home/b'});
    });

    test('our own backup brings everything back', () async {
      SharedPreferences.setMockInitialValues({'accent': 5, 'jam_name': 'Zoé'});
      final preferences = await SharedPreferences.getInstance();
      final folder = Directory.systemTemp.createTempSync('own');
      addTearDown(() => folder.deleteSync(recursive: true));
      final lists = PlaylistStore(database, '/home');
      await annotations.addTag('Calme', ['/m/a']);
      await annotations.addMarker('/m/a', 4, 'Pont');
      final list = await lists.create('Soir : été');
      await lists.add(list, ['/m/a', '/home/b']);
      await lists.sortBy(list, PlaylistSort.title);
      final images = ArtistImages(Directory('${folder.path}/a'), preferences);
      await images.set('Joe', [1, 2]);
      final lyrics = LyricsStore(Directory('${folder.path}/l'))
        ..save('t', 'a', 'paroles');
      final bytes = await exportBackup(
        annotations: annotations,
        playlists: lists,
        images: images,
        lyrics: lyrics,
        favourites: Favourites(preferences),
        spoken: Spoken(preferences, '/home'),
        preferences: preferences,
      );

      SharedPreferences.setMockInitialValues({});
      final empty = await SharedPreferences.getInstance();
      final other = AppDatabase(NativeDatabase.memory());
      addTearDown(other.close);
      final restored = PlaylistStore(other, '/home');
      final result = await importBackup(
        bytes,
        songs: [song('/m/a'), song('/home/b')],
        annotations: Annotations(other, '/home'),
        playlists: restored,
        artists: ArtistSettings(empty),
        images: ArtistImages(Directory('${folder.path}/a2'), empty),
        lyrics: LyricsStore(Directory('${folder.path}/l2')),
        favourites: Favourites(empty),
        spoken: Spoken(empty, '/home'),
        preferences: empty,
      );
      expect(
        (result.tags, result.markers, result.playlists, result.images),
        (1, 1, 1, 1),
      );
      expect((result.lyrics, result.settings), (1, 2));
      expect(empty.getString('jam_name'), 'Zoé');
      final (back, size) = (await restored.watchAll().first).single;
      expect((back.name, back.sort, size), ('Soir : été', 'title', 2));
      expect(result.missing, isEmpty);
    });

    test('a backup of the Android version is merged once', () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final artists = ArtistSettings(preferences);
      final json = jsonEncode({
        'tags': [
          {'id': 7, 'name': 'Calme', 'key': 'calme'},
        ],
        'songTags': [
          {'tagId': 7, 'songId': 1, 'path': '/old/Album/a.mp3', 'duration': 1},
        ],
        'comments': [
          {
            'id': 1,
            'songId': 1,
            'path': '/gone.mp3',
            'duration': 1,
            'text': 'x',
            'createdAt': 5,
            'updatedAt': 6,
          },
        ],
        'markers': [
          {
            'id': 1,
            'songId': 1,
            'path': '/old/Album/a.mp3',
            'duration': 1,
            'position': 3000,
            'label': 'Refrain',
          },
        ],
        'listens': [
          {
            'id': 1,
            'songId': 1,
            'path': '/old/Album/a.mp3',
            'duration': 1000,
            'title': 'a',
            'artist': 'b',
            'playedAt': 9,
          },
        ],
      });
      final archive = Archive();
      void add(String name, String text) {
        final bytes = utf8.encode(text);
        archive.addFile(ArchiveFile(name, bytes.length, bytes));
      }

      add('annotations.json', json);
      add('artistImages/custom_artist_images/#1#The_Band.jpeg', 'x');
      add('Playlists/Soir.m3u', '#EXTM3U\n/old/Album/a.mp3\n');
      add(
        'prefs/x.perso_preferences.xml',
        '<map><string name="artist_separator_overrides">'
            '{&quot;A \\u0026 B&quot;:&quot;&quot;}</string></map>',
      );
      final bytes = ZipEncoder().encode(archive);
      final folder = Directory.systemTemp.createTempSync('backup');
      addTearDown(() => folder.deleteSync(recursive: true));
      Future<Imported> run() => importBackup(
        bytes,
        songs: [song('/new/Album/a.mp3', 'The Band')],
        annotations: annotations,
        playlists: PlaylistStore(database, '/home'),
        artists: artists,
        images: ArtistImages(folder, preferences),
        lyrics: LyricsStore(Directory('${folder.path}/lyrics')),
        favourites: Favourites(preferences),
        spoken: Spoken(preferences, '/home'),
      );

      final first = await run();
      expect(first.images, 1);
      expect(ArtistImages(folder, preferences).of('the band'), isNotNull);
      expect(
        (first.tags, first.comments, first.markers, first.listens),
        (1, 1, 1, 1),
      );
      expect(first.missing, {'/gone.mp3'});
      final again = await run();
      expect(
        (again.tags, again.comments, again.markers, again.listens),
        (0, 0, 0, 0),
      );
      expect(await annotations.matching('calme'), {'/new/Album/a.mp3'});
      expect(await database.select(database.playlists).get(), hasLength(1));
      expect(await database.select(database.entries).get(), hasLength(1));
      expect(artists.overrides, {'A & B': ''});
    });
  });
}
