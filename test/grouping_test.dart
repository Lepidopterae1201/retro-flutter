// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:retro_phalene/data/database.dart';
import 'package:retro_phalene/data/grouping.dart';
import 'package:retro_phalene/ui/common.dart';
import 'package:retro_phalene/ui/navigation.dart';

Song song(
  String title, {
  String artist = '',
  String album = '',
  String albumArtist = '',
  int track = 0,
  String folder = '/m',
}) => Song(
  id: title.hashCode,
  path: '$folder/$title.mp3',
  title: title,
  artist: artist,
  album: album,
  albumArtist: albumArtist,
  genre: '',
  track: track,
  disc: 0,
  durationMs: 0,
  year: 0,
  size: 0,
  modified: 0,
  added: DateTime(2026),
);

void main() {
  test('albums are in track order and split by album artist', () {
    final found = albums([
      song('b', album: 'A', albumArtist: 'X', track: 2),
      song('a', album: 'A', albumArtist: 'X', track: 1),
      song('c', album: 'A', albumArtist: 'Z'),
    ]);
    expect(found.map((g) => g.subtitle), ['X', 'Z']);
    expect(found.first.songs.map((s) => s.title), ['a', 'b']);
  });

  test('artists ignore capitals and unknown ones are named', () {
    final found = artists([
      song('a', artist: 'Moi'),
      song('b', artist: 'moi'),
      song('c'),
    ]);
    expect(found.map((g) => (g.title, g.songs.length)), [
      (unknownArtist, 1),
      ('Moi', 2),
    ]);
  });

  test('folders are named after their last part', () {
    expect(folders([song('a', folder: '/m/Itamora')]).single.title, 'Itamora');
  });

  test('search ignores accents and wants every word', () {
    final all = [song('Ni ange ni démon', artist: 'Moi'), song('Autre')];
    expect(search(all, 'DEMON moi').single.title, 'Ni ange ni démon');
    expect(search(all, 'demon autre'), isEmpty);
    expect(search(all, '  '), isEmpty);
  });

  test('a saved order keeps its places and receives new pages', () {
    final order = Navigation.decodeOrder(['search', 'disparu', 'songs']);
    expect(order.take(2), [Destination.search, Destination.songs]);
    expect(order.toSet(), Destination.values.toSet());
  });

  test('durations are readable', () {
    expect(time(const Duration(seconds: 65)), '1:05');
    expect(time(const Duration(hours: 1, seconds: 5)), '1:00:05');
  });

  testWidgets('every page can be reached on a narrow screen', (tester) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Destination? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: ScrollingBar(
            destinations: Destination.values,
            selected: Destination.songs,
            onSelected: (d) => chosen = d,
          ),
        ),
      ),
    );
    await tester.drag(find.byType(ListView), const Offset(-2000, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Réglages'));
    expect(chosen, Destination.settings);
  });
}
