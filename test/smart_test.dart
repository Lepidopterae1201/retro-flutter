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
import 'package:retro_phalene/data/smart.dart';

Song song(
  String title, {
  String artist = '',
  String genre = '',
  int year = 0,
  int daysAgo = 100,
}) => Song(
  id: title.hashCode,
  path: '/m/$title.mp3',
  title: title,
  artist: artist,
  album: '',
  albumArtist: '',
  genre: genre,
  track: 0,
  disc: 0,
  durationMs: 1000,
  year: year,
  size: 0,
  modified: 0,
  added: DateTime(2026, 12, 6).subtract(Duration(days: daysAgo)),
);

void main() {
  final now = DateTime(2026, 12, 6);
  final songs = [
    song('a', artist: 'Étienne', year: 2015, genre: 'Rock'),
    song('b', artist: 'Zoé', year: 2005, daysAgo: 3),
    song('c', year: 0),
  ];
  final facts = Facts(
    now: now,
    plays: {'/m/a.mp3': 5, '/m/b.mp3': 1},
    tags: {
      '/m/a.mp3': {'soiree', 'sport'},
      '/m/b.mp3': {'soiree'},
    },
  );
  List<String> run(SmartRule rule) =>
      rule.apply(songs, facts).map((s) => s.title).toList();

  test('every condition must be met, tags and artists ignore accents', () {
    expect(run(const SmartRule(id: 'x', name: 'x', tags: ['Soirée'])), [
      'a',
      'b',
    ]);
    expect(
      run(const SmartRule(id: 'x', name: 'x', tags: ['soirée', 'sport'])),
      ['a'],
    );
    expect(run(const SmartRule(id: 'x', name: 'x', artist: 'etienne')), ['a']);
  });

  test('years leave out songs without one', () {
    expect(run(const SmartRule(id: 'x', name: 'x', yearFrom: 2010)), ['a']);
    expect(run(const SmartRule(id: 'x', name: 'x', yearTo: 2010)), ['b']);
  });

  test('plays, recent additions, order and limit', () {
    expect(run(const SmartRule(id: 'x', name: 'x', maxPlays: 0)), ['c']);
    expect(run(const SmartRule(id: 'x', name: 'x', addedDays: 7)), ['b']);
    expect(
      run(
        const SmartRule(
          id: 'x',
          name: 'x',
          minPlays: 1,
          order: SmartOrder.plays,
        ),
      ),
      ['a', 'b'],
    );
    expect(
      run(
        const SmartRule(id: 'x', name: 'x', order: SmartOrder.added, limit: 1),
      ),
      ['b'],
    );
  });

  test('a rule survives being saved', () {
    const rule = SmartRule(
      id: 'smart:1',
      name: 'n',
      tags: ['t'],
      yearFrom: 2000,
      order: SmartOrder.random,
      limit: 5,
    );
    final back = SmartRule.fromJson(rule.toJson());
    expect(back.tags, ['t']);
    expect(
      (back.name, back.yearFrom, back.order, back.limit),
      ('n', 2000, SmartOrder.random, 5),
    );
  });
}
