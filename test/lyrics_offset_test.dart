// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:retro_phalene/lyrics/store.dart';

void main() {
  test(
    'the offset is kept per song, follows renames and ends with the lyrics',
    () {
      final dir = Directory.systemTemp.createTempSync('lyrics');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = LyricsStore(dir);
      expect(store.offset('A', 'B'), 0);
      store.setOffset('A', 'B', -1500);
      expect(store.offset('A', 'B'), -1500);
      store.renamed('A', 'B', 'C', 'D');
      expect(store.offset('C', 'D'), -1500);
      expect(store.offset('A', 'B'), 0);
      // New lyrics come with their own timing.
      store.save('C', 'D', '[00:01.00] x');
      expect(store.offset('C', 'D'), 0);
      store.setOffset('C', 'D', 300);
      store.setOffset('C', 'D', 0);
      expect(store.offset('C', 'D'), 0);
    },
  );
}
