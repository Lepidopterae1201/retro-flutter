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
  test(
    'the time left never goes below zero and waiting keeps the deadline',
    () {
      final now = DateTime(2026, 12, 6, 22);
      final timer = SleepTimer(now.add(const Duration(minutes: 10)), true);
      expect(timer.left(now), const Duration(minutes: 10));
      expect(timer.left(now.add(const Duration(minutes: 11))), Duration.zero);
      final waiting = timer.toWait;
      expect(
        (waiting.waiting, waiting.finishSong, waiting.until),
        (true, true, timer.until),
      );
    },
  );
}
