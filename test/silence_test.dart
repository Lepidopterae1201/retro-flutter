// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'package:flutter_test/flutter_test.dart';
import 'package:retro_phalene/player/silence.dart';

void main() {
  // 50 ms slices: 20 slices a second.
  List<double> song({int before = 0, int sound = 100, int after = 0}) => [
    ...List.filled(before, 0.0),
    ...List.filled(sound, 0.5),
    ...List.filled(after, 0.0),
  ];

  Silences find(List<double> peaks) =>
      findSilences(peaks, sliceMs: 50, threshold: 0.01);

  test('the silence at each end is measured', () {
    final found = find(song(before: 20, after: 100));
    expect(found.startMs, 1000);
    expect(found.endMs, 5000);
  });

  test('short silences are left alone', () {
    final found = find(song(before: 4, after: 10));
    expect((found.startMs, found.endMs), (0, 0));
  });

  test('a hidden track after a long pause is not cut', () {
    final peaks = [...song(), ...List.filled(200, 0.0), ...song(sound: 20)];
    expect(find(peaks).endMs, 0);
  });

  test('a song that is all silence is not trimmed', () {
    expect(find(List.filled(500, 0.0)).endMs, 0);
  });

  test('quiet music counts as sound with the careful threshold', () {
    final quiet = [
      ...List.filled(40, 0.5),
      ...List.filled(40, 0.005),
      ...List.filled(100, 0.0),
    ];
    expect(findSilences(quiet, sliceMs: 50, threshold: 0.01).endMs, 7000);
    expect(findSilences(quiet, sliceMs: 50, threshold: 0.003).endMs, 5000);
  });

  test('the level is the mean of the sounding slices', () {
    final found = findSilences(
      [0.0, 0.4, 0.2, 0.0],
      sliceMs: 50,
      threshold: 0.01,
    );
    expect(found.level, closeTo(0.3, 1e-9));
  });
}
