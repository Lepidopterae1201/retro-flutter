// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'package:flutter_test/flutter_test.dart';
import 'package:retro_phalene/data/cleanup.dart';
import 'package:retro_phalene/data/database.dart';
import 'package:retro_phalene/player/effects.dart';

Song song(
  String title, {
  String artist = 'A',
  int ms = 180000,
  String path = '',
  String album = 'x',
  int year = 2000,
}) => Song(
  id: path.hashCode,
  path: path.isEmpty ? '/m/$title-$ms.mp3' : path,
  title: title,
  artist: artist,
  album: album,
  albumArtist: '',
  genre: 'g',
  track: 0,
  disc: 0,
  durationMs: ms,
  year: year,
  size: 0,
  modified: 0,
  added: DateTime(2026),
);

void main() {
  test('copies of one recording are found, other songs are left', () {
    final groups = duplicates([
      song('Été', ms: 180000),
      song('ete', ms: 181500),
      song('Été', ms: 300000),
      song('Autre'),
      song('Été', artist: 'B'),
    ]);
    expect(groups.length, 1);
    expect(groups.single.map((s) => s.durationMs), [180000, 181500]);
  });

  test('what a song lacks is told', () {
    expect(missingTags(song('a')), isEmpty);
    expect(missingTags(song('a', artist: '', year: 0)), ['artist', 'year']);
  });

  test('presets stay within the range and flat is flat', () {
    for (final preset in presets) {
      final gains = gainsFor(preset, 5, 10);
      expect(gains.length, 5);
      expect(gains.every((g) => g >= -10 && g <= 10), isTrue);
    }
    expect(gainsFor(presets.first, 5, 10), List.filled(5, 0.0));
    final bass = gainsFor(presets[1], 5, 10);
    expect(bass.first, greaterThan(bass.last));
  });
}
