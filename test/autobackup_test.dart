// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'package:flutter_test/flutter_test.dart';
import 'package:retro_phalene/tags/autobackup.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('only the newest backups are kept, other files are never touched', () {
    final names = [
      for (var d = 1; d <= 8; d++)
        'phalene-music-2026-12-${d.toString().padLeft(2, '0')}.rmbak',
      'photo.jpg',
      'phalene-music-notes.txt',
    ];
    expect(toPrune(names), [
      'phalene-music-2026-12-01.rmbak',
      'phalene-music-2026-12-02.rmbak',
      'phalene-music-2026-12-03.rmbak',
    ]);
    expect(toPrune(names.take(3)), isEmpty);
  });

  test('a backup is due after a week, only when switched on', () async {
    SharedPreferences.setMockInitialValues({});
    final backup = AutoBackup(await SharedPreferences.getInstance());
    final now = DateTime(2026, 12, 6);
    expect(backup.due(now), isFalse);
    await backup.setEnabled(true);
    expect(backup.due(now), isTrue);
    SharedPreferences.setMockInitialValues({
      'auto_backup': true,
      'auto_backup_last': now
          .subtract(const Duration(days: 3))
          .millisecondsSinceEpoch,
    });
    final recent = AutoBackup(await SharedPreferences.getInstance());
    expect(recent.due(now), isFalse);
    expect(recent.due(now.add(const Duration(days: 5))), isTrue);
  });

  test('names carry the day', () {
    expect(backupName(DateTime(2026, 1, 5)), 'phalene-music-2026-01-05.rmbak');
  });
}
