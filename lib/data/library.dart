// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'dart:io';
import 'dart:isolate';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../tags/annotations.dart';
import 'database.dart';
import 'scanner.dart';

/// The songs of the device, kept up to date in the database.
class Library {
  Library(
    this.database, {
    required this.roots,
    required this.importFolder,
    this.annotations,
  });

  final Annotations? annotations;

  final AppDatabase database;

  /// Folders that are searched for music.
  final List<String> roots;

  /// Where imported files are copied.
  final Directory importFolder;

  final scanning = ValueNotifier(false);

  Stream<List<Song>> watchSongs() => (database.select(
    database.songs,
  )..orderBy([(s) => OrderingTerm(expression: s.title.lower())])).watch();

  Future<void>? _running;
  bool _again = false;

  /// Asked during a scan, another one follows it: what changed meanwhile may
  /// have been missed. Completes once the library is up to date.
  Future<void> rescan() {
    _again = true;
    return _running ??= _rescan().whenComplete(() => _running = null);
  }

  Future<void> _rescan() async {
    scanning.value = true;
    try {
      while (_again) {
        _again = false;
        await _scan();
      }
    } finally {
      scanning.value = false;
    }
  }

  Future<void> _scan() async {
    final rows = await database.select(database.songs).get();
    final known = {
      for (final s in rows) s.path: (size: s.size, modified: s.modified),
    };
    final folders = roots;
    final result = await Isolate.run(() => scan(folders, known));
    await _follow(rows, result);
    await _store(result);
  }

  /// A file that left one place and appeared in another, unchanged, takes its
  /// playlists and annotations with it.
  Future<void> _follow(List<Song> rows, ScanResult result) async {
    final annotations = this.annotations;
    if (annotations == null || result.gone.isEmpty) return;
    final before = {for (final s in rows) s.path: s};
    for (final gone in result.gone) {
      final old = before[gone]!;
      final same = result.changed.where(
        (f) =>
            !before.containsKey(f.path) &&
            f.size == old.size &&
            f.modified == old.modified,
      );
      // Two candidates: better not guess.
      if (same.length == 1) await annotations.moved(gone, same.single.path);
    }
  }

  Future<void> _store(ScanResult result) => database.transaction(() async {
    for (final path in result.gone) {
      await (database.delete(
        database.songs,
      )..where((s) => s.path.equals(path))).go();
    }
    final now = DateTime.now();
    for (final f in result.changed) {
      final values = SongsCompanion.insert(
        path: f.path,
        title: f.title,
        artist: f.artist,
        album: f.album,
        albumArtist: f.albumArtist,
        genre: f.genre,
        track: f.track,
        disc: f.disc,
        durationMs: f.durationMs,
        year: Value(f.year),
        size: f.size,
        modified: f.modified,
        added: now,
      );
      // A modified file keeps its identifier and the day it appeared.
      await database
          .into(database.songs)
          .insert(
            values,
            onConflict: DoUpdate(
              (_) => values.copyWith(added: const Value.absent()),
              target: [database.songs.path],
            ),
          );
    }
  });

  /// A free place for [name]: nothing already imported is overwritten.
  File place(String name) {
    importFolder.createSync(recursive: true);
    var file = File(p.join(importFolder.path, name));
    for (var i = 2; file.existsSync(); i++) {
      file = File(
        p.join(
          importFolder.path,
          '${p.basenameWithoutExtension(name)} ($i)${p.extension(name)}',
        ),
      );
    }
    return file;
  }
}
