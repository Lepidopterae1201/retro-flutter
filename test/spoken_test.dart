// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:retro_phalene/player/handler.dart';
import 'package:retro_phalene/radio/stations.dart';
import 'package:retro_phalene/spoken/chapters.dart';
import 'package:retro_phalene/spoken/spoken.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<SharedPreferences> empty() {
    SharedPreferences.setMockInitialValues({});
    return SharedPreferences.getInstance();
  }

  // Written by ffmpeg: the files the Kotlin reader is meant for.
  for (final name in ['chapters.mp3', 'chapters.m4b', 'quicktime.m4b']) {
    test('chapters of $name', () {
      expect(
        readChapters(
          'test/data/$name',
        ).map((c) => (c.start.inSeconds, c.title)),
        [(0, 'Début'), (1, 'Suite')],
      );
    });
  }

  test('spoken files: reserved folders, marks and positions', () async {
    final spoken = Spoken(await empty(), '/home');
    expect(spoken.isSpoken('/s/Podcasts/a.mp3'), isTrue);
    expect(spoken.isSpoken('/s/Music/a.mp3'), isFalse);
    spoken.toggleFolder('/s/Music');
    expect(spoken.isSpoken('/s/Music/a.mp3'), isTrue);
    expect(spoken.toggle(['/s/Music/a.mp3']), isFalse);
    expect(spoken.isSpoken('/s/Music/a.mp3'), isFalse);

    const file = '/s/Podcasts/a.mp3';
    const length = Duration(minutes: 1);
    spoken.keep(file, const Duration(seconds: 30), length);
    expect(spoken.position(file).inSeconds, 30);
    spoken.keep(file, const Duration(seconds: 58), length);
    expect(spoken.position(file), Duration.zero);
    spoken.keep('/s/Music/a.mp3', const Duration(seconds: 30), length);
    expect(spoken.position('/s/Music/a.mp3'), Duration.zero);
  });

  test('only a file heard to its end starts over', () {
    final at = DateTime(2026);
    PlaybackEvent event(int seconds) => PlaybackEvent(
      updatePosition: Duration(seconds: seconds),
      updateTime: at,
      duration: const Duration(minutes: 10),
    );
    expect(reachedEnd(event(120), at.add(const Duration(seconds: 3))), isFalse);
    expect(reachedEnd(event(590), at.add(const Duration(seconds: 9))), isTrue);
  });

  test('a backup adds without replacing', () async {
    final spoken = Spoken(await empty(), '/home');
    spoken.toggle(['/n/a.mp3']);
    spoken.keep('/n/a.mp3', const Duration(seconds: 20), null);
    final added = spoken.restore(
      jsonEncode({
        'folders': ['/s/Lectures'],
        'speed': 1.5,
        'positions': {'/o/a.mp3': 9000, '/o/b.mp3': 7000},
      }),
      (path) => path.replaceFirst('/o/', '/n/'),
    );
    expect(added, 1);
    expect(spoken.speed, 1.5);
    expect(spoken.position('/n/a.mp3').inSeconds, 20);
    expect(spoken.position('/n/b.mp3').inSeconds, 7);

    final favourites = Favourites(await empty());
    final stations = Station.list(
      '[{"stationuuid":"1","name":"B","url":"http://b"},'
      '{"name":"a","url_resolved":"http://a","bitrate":128},'
      '{"name":"sans adresse"}]',
    );
    expect(favourites.merge(stations), 2);
    expect(favourites.merge(stations), 0);
    expect(favourites.all.map((s) => s.name), ['a', 'B']);
  });
}
