// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:retro_phalene/player/order.dart';

void main() {
  final queue = ['a', 'b', 'c', 'd', 'e'];

  test('shuffling puts the current song first and keeps all of them', () {
    final mixed = shuffled(queue, 2, Random(1));
    expect(mixed.first, 'c');
    expect(mixed.toSet(), queue.toSet());
    expect(mixed.length, queue.length);
    expect(queue, ['a', 'b', 'c', 'd', 'e']);
  });

  test('unshuffling restores the order, additions at the end', () {
    expect(unshuffled(['c', 'x', 'a', 'b'], queue, (s) => s), [
      'a',
      'b',
      'c',
      'x',
    ]);
  });
}
