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
import 'package:retro_phalene/tags/recap.dart';

Listen listen(int i, DateTime at, {String artist = 'A'}) => Listen(
  id: i,
  path: 'song${i % 30}.mp3',
  title: 'Titre ${i % 30}',
  artist: artist,
  durationMs: 180000,
  playedAt: at.millisecondsSinceEpoch,
);

void main() {
  List<String> split(String artist, String title) => [artist];

  test('the recap comes from mid-December to the end of January', () {
    expect(recapYear(DateTime(2026, 12, 14)), isNull);
    expect(recapYear(DateTime(2026, 12, 15)), 2026);
    expect(recapYear(DateTime(2027, 1, 20)), 2026);
    expect(recapYear(DateTime(2027, 2, 1)), isNull);
    expect(recapYear(DateTime(2026, 6, 1)), isNull);
  });

  test('a year without enough listening has no recap', () {
    final few = [for (var i = 0; i < 50; i++) listen(i, DateTime(2026, 3, 1))];
    expect(recapOf(few, 2026, split, (_) => ''), isNull);
    // Many listens of very few songs is not enough either.
    final same = [
      for (var i = 0; i < 200; i++) listen(i * 30, DateTime(2026, 3, 1)),
    ];
    expect(recapOf(same, 2026, split, (_) => ''), isNull);
  });

  test('the recap finds the best month and day, and ignores other years', () {
    final all = [
      for (var i = 0; i < 90; i++) listen(i, DateTime(2026, 5, 1 + i % 20)),
      for (var i = 90; i < 120; i++)
        listen(i, DateTime(2026, 8, 12, 10, i - 90)),
      // Another year, not counted.
      for (var i = 0; i < 400; i++) listen(i, DateTime(2025, 1, 1)),
    ];
    final recap = recapOf(all, 2026, split, (_) => 'Rock')!;
    expect(recap.listens, 120);
    expect(recap.bestMonth, (5, 90));
    expect(recap.bestDay, (DateTime(2026, 8, 12), 30));
    expect(recap.genres.single.$1, 'Rock');
    expect(recap.heard, const Duration(minutes: 3 * 120));
  });
}
