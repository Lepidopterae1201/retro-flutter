import 'dart:io';
import 'dart:isolate';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'database.dart';
import 'scanner.dart';

/// The songs of the device, kept up to date in the database.
class Library {
  Library(this.database, {required this.roots, required this.importFolder});

  final AppDatabase database;

  /// Folders that are searched for music.
  final List<String> roots;

  /// Where imported files are copied.
  final Directory importFolder;

  final scanning = ValueNotifier(false);

  Stream<List<Song>> watchSongs() => (database.select(
    database.songs,
  )..orderBy([(s) => OrderingTerm(expression: s.title.lower())])).watch();

  Future<void> rescan() async {
    if (scanning.value) return;
    scanning.value = true;
    try {
      final rows = await database.select(database.songs).get();
      final known = {
        for (final s in rows) s.path: (size: s.size, modified: s.modified),
      };
      final folders = roots;
      final result = await Isolate.run(() => scan(folders, known));
      await _store(result);
    } finally {
      scanning.value = false;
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
