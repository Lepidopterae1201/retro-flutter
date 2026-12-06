// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:retro_phalene/data/database.dart';
import 'package:retro_phalene/data/m3u.dart';
import 'package:retro_phalene/data/playlists.dart';
import 'package:retro_phalene/data/search_history.dart';

Song song(int id, String title, {String artist = '', String genre = ''}) =>
    Song(
      id: id,
      path: '/m/$title.mp3',
      title: title,
      artist: artist,
      album: '',
      albumArtist: '',
      genre: genre,
      track: 0,
      disc: 0,
      durationMs: 61500,
      year: 0,
      size: 0,
      modified: 0,
      added: DateTime(2026),
    );

void main() {
  final songs = [
    song(1, 'zèbre', artist: 'B'),
    song(2, 'Été', artist: 'A'),
    song(3, 'abri', artist: 'B'),
  ];
  List<int> ids(PlaylistSort sort, [List<Song>? of]) => [
    for (final s in sort.apply(of ?? songs)) s.id,
  ];

  test('sorts ignoring capitals and accents', () {
    expect(ids(PlaylistSort.manual), [1, 2, 3]);
    expect(ids(PlaylistSort.title), [3, 2, 1]);
    expect(ids(PlaylistSort.artist), [2, 3, 1]);
    expect(PlaylistSort.of('unknown'), PlaylistSort.manual);
  });

  test('songs without genre come last', () {
    expect(
      ids(PlaylistSort.genre, [
        song(1, 'c', genre: 'Rock'),
        song(2, 'b'),
        song(3, 'a'),
      ]),
      [1, 3, 2],
    );
  });

  test('an M3U written can be read back', () {
    final text = writeM3u(songs);
    expect(text, startsWith('#EXTM3U\n#EXTINF:61,B - zèbre\n/m/zèbre.mp3\n'));
    expect(readM3u('\uFEFF$text'), [for (final s in songs) s.path]);
  });

  test('a list from another device finds the closest file', () {
    const paths = ['/a/Un/piste.mp3', '/a/Deux/piste.mp3', '/a/x.mp3'];
    expect(
      matchM3u([r'C:\Musique\Deux\Piste.mp3', 'x.mp3', 'absent.mp3'], paths),
      ['/a/Deux/piste.mp3', '/a/x.mp3'],
    );
  });

  test('search history: newest first, no duplicates, ten at most', () {
    expect(remember(['de', 'abc'], ' Abc '), ['Abc', 'de']);
    expect(remember(['de'], 'a'), ['de']);
    expect(remember([for (var i = 0; i < 10; i++) 'q$i'], 'new').length, 10);
  });

  test('a playlist keeps its order and no duplicates', () async {
    final database = AppDatabase(NativeDatabase.memory());
    final store = PlaylistStore(database, '/home');
    final id = await store.create('A');
    expect(await store.add(id, ['/home/a', '/x/b', '/home/a']), 2);
    expect(await store.add(id, ['/x/b', '/x/c']), 1);
    await store.move(id, '/x/c', '/home/a');
    await store.remove(id, '/x/b');
    expect(await store.watchPaths(id).first, ['/x/c', '/home/a']);
    // The application's folder may move: only the end is kept.
    expect(await PlaylistStore(database, '/new').watchPaths(id).first, [
      '/x/c',
      '/new/a',
    ]);
    await store.delete(id);
    expect(await database.select(database.entries).get(), isEmpty);
    await database.close();
  });

  test('the database of step 1 is upgraded without losing songs', () async {
    final folder = Directory.systemTemp.createTempSync('migration');
    final file = File('${folder.path}/db');
    var database = AppDatabase(NativeDatabase(file));
    await database.into(database.songs).insert(songs.first);
    // Back to what step 1 had.
    for (final statement in [
      for (final table in [
        'song_tags',
        'tags',
        'comments',
        'markers',
        'listens',
      ])
        'DROP TABLE $table',
      'DROP TABLE entries',
      'DROP TABLE playlists',
      'ALTER TABLE songs DROP COLUMN year',
      'PRAGMA user_version = 1',
    ]) {
      await database.customStatement(statement);
    }
    await database.close();
    database = AppDatabase(NativeDatabase(file));
    final kept = await database.select(database.songs).getSingle();
    expect((kept.title, kept.year, kept.modified), ('zèbre', 0, -1));
    expect(await PlaylistStore(database, '/').create('A'), 1);
    await database.close();
    folder.deleteSync(recursive: true);
  });
}
