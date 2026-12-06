// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'package:flutter_test/flutter_test.dart';
import 'package:retro_phalene/player/mix.dart';

void main() {
  test('the volumes cross with steady power', () {
    final (start, _) = mixVolumes(0);
    final (_, end) = mixVolumes(1);
    expect(start, closeTo(1, 1e-6));
    expect(end, closeTo(1, 1e-6));
    expect(mixVolumes(1).$1, closeTo(0, 1e-6));
    for (final x in [0.1, 0.3, 0.5, 0.8]) {
      final (a, b) = mixVolumes(x);
      expect(a * a + b * b, closeTo(1, 1e-3));
    }
  });

  test('a mix starts near the end of a long enough song with a next one', () {
    bool mix(int seconds, int left, {int total = 200, bool next = true}) =>
        shouldMix(
          seconds: seconds,
          duration: Duration(seconds: total),
          position: Duration(seconds: total - left),
          hasNext: next,
        );
    expect(mix(6, 5), isTrue);
    expect(mix(6, 30), isFalse);
    expect(mix(0, 5), isFalse);
    expect(mix(6, 5, next: false), isFalse);
    // Too short for such a mix: a 10 s jingle is left alone.
    expect(mix(6, 5, total: 10), isFalse);
  });
}
