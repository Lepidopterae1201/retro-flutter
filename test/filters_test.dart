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
import 'package:retro_phalene/data/filters.dart';
import 'package:shared_preferences/shared_preferences.dart';

Song song(String path, [int seconds = 100]) => Song(
  id: path.hashCode,
  path: path,
  title: path,
  artist: '',
  album: '',
  albumArtist: '',
  genre: '',
  track: 0,
  disc: 0,
  durationMs: seconds * 1000,
  year: 0,
  size: 0,
  modified: 0,
  added: DateTime(2026),
);

void main() {
  late Filters filters;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    filters = Filters(await SharedPreferences.getInstance());
  });

  final all = [
    song('/m/a.mp3'),
    song('/m/sub/b.mp3'),
    song('/mm/c.mp3'),
    song('/m/court.mp3', 10),
    song('/m/inconnu.mp3', 0),
  ];
  List<String> kept() => [for (final s in filters.apply(all)) s.path];

  test('the blacklist covers subfolders but not namesakes', () {
    filters.exclude('/m');
    expect(kept(), ['/mm/c.mp3']);
  });

  test('a whitelist keeps only its folders, the blacklist still applies', () {
    filters.allow('/m');
    filters.exclude('/m/sub');
    expect(kept(), ['/m/a.mp3', '/m/court.mp3', '/m/inconnu.mp3']);
  });

  test('short songs leave, those of unknown duration stay', () {
    filters.minimum(30);
    expect(kept(), isNot(contains('/m/court.mp3')));
    expect(kept(), contains('/m/inconnu.mp3'));
  });

  test('hidden songs and settings survive a restart', () async {
    filters.hide('/m/a.mp3');
    filters.minimum(15);
    final again = Filters(await SharedPreferences.getInstance());
    expect((again.hidden.single, again.minimumSeconds), ('/m/a.mp3', 15));
    again.show('/m/a.mp3');
    expect(again.keeps(all.first), isTrue);
  });
}
