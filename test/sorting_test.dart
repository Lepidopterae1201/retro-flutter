// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'package:flutter_test/flutter_test.dart';
import 'package:retro_phalene/data/database.dart';
import 'package:retro_phalene/data/grouping.dart';
import 'package:retro_phalene/data/sorting.dart';
import 'package:shared_preferences/shared_preferences.dart';

Song song(
  String title, {
  String artist = '',
  int year = 0,
  int ms = 0,
  int day = 1,
}) => Song(
  id: title.hashCode,
  path: '/m/$title.mp3',
  title: title,
  artist: artist,
  album: '',
  albumArtist: '',
  genre: '',
  track: 0,
  disc: 0,
  durationMs: ms,
  year: year,
  size: 0,
  modified: 0,
  added: DateTime(2026, 1, day),
);

void main() {
  final byName = songKeys.first;
  final byAdded = songKeys.firstWhere((k) => k.name == 'added');

  test('songs are ordered without capitals or accents, both ways', () {
    final songs = [song('b'), song('É'), song('a')];
    expect(sortSongs(songs, byName, true).map((s) => s.title), ['a', 'b', 'É']);
    expect(sortSongs(songs, byName, false).map((s) => s.title), [
      'É',
      'b',
      'a',
    ]);
  });

  test('ties are broken by title', () {
    final songs = [
      song('b', year: 2000),
      song('a', year: 2000),
      song('c', year: 2010),
    ];
    final year = songKeys.firstWhere((k) => k.name == 'year');
    expect(sortSongs(songs, year, false).map((s) => s.title), ['c', 'a', 'b']);
  });

  test('recently added come first by default', () {
    final songs = [song('a', day: 1), song('b', day: 3), song('c', day: 2)];
    expect(sortSongs(songs, byAdded, byAdded.ascending).map((s) => s.title), [
      'b',
      'c',
      'a',
    ]);
  });

  test('groups are ordered by size', () {
    final groups = artists([
      song('a', artist: 'X'),
      song('b', artist: 'Y'),
      song('c', artist: 'Y'),
    ]);
    final count = artistKeys.firstWhere((k) => k.name == 'count');
    expect(sortGroups(groups, count, false).map((g) => g.title), ['Y', 'X']);
  });

  test(
    'choosing the same way again reverses it, and it is remembered',
    () async {
      SharedPreferences.setMockInitialValues({});
      final sorting = Sorting(await SharedPreferences.getInstance());
      expect(sorting.of('songs', songKeys).$2, isTrue);
      sorting.choose('songs', songKeys, byName);
      expect(sorting.of('songs', songKeys).$2, isFalse);
      sorting.choose('songs', songKeys, byAdded);
      expect(sorting.of('songs', songKeys), (byAdded, false));
    },
  );
}
