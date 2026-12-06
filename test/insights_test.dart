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
import 'package:retro_phalene/tags/insights.dart';

Listen at(DateTime t) => Listen(
  id: t.millisecondsSinceEpoch,
  path: 'a.mp3',
  title: 't',
  artist: 'a',
  durationMs: 1,
  playedAt: t.millisecondsSinceEpoch,
);

void main() {
  final now = DateTime(2026, 12, 6, 20);

  test('a streak runs to today or yesterday, and the best is kept', () {
    final days = [
      DateTime(2026, 11, 1),
      DateTime(2026, 11, 2),
      DateTime(2026, 11, 3),
      DateTime(2026, 11, 4),
      DateTime(2026, 12, 4),
      DateTime(2026, 12, 5),
    ];
    final s = streaks(days, now);
    expect((s.current, s.best), (2, 4));
    // Nothing since two days: the run is over.
    expect(streaks(days.take(4), now).current, 0);
    expect(streaks([], now), (current: 0, best: 0));
  });

  test('hours and the same day of past years', () {
    final hours = byHour([
      DateTime(2026, 1, 1, 8),
      DateTime(2026, 1, 2, 8, 30),
    ]);
    expect(hours[8], 2);
    expect(hours.reduce((a, b) => a + b), 2);
    final earlier = onThisDay([
      at(DateTime(2025, 12, 6, 9)),
      at(DateTime(2025, 12, 7, 9)),
      at(DateTime(2026, 12, 6, 9)),
    ], now);
    expect(earlier.length, 1);
  });

  test('change is a percentage, or nothing without a basis', () {
    expect(change(150, 100), 50);
    expect(change(50, 100), -50);
    expect(change(5, 0), isNull);
  });
}
