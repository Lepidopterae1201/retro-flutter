// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'database.g.dart';

/// One row for each audio file found.
class Songs extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get path => text().unique()();
  TextColumn get title => text()();
  TextColumn get artist => text()();
  TextColumn get album => text()();
  TextColumn get albumArtist => text()();
  TextColumn get genre => text()();
  IntColumn get track => integer()();
  IntColumn get disc => integer()();
  IntColumn get durationMs => integer()();
  IntColumn get year => integer().withDefault(const Constant(0))();

  /// Size and date tell whether the file changed since it was read.
  IntColumn get size => integer()();
  IntColumn get modified => integer()();
  DateTimeColumn get added => dateTime()();
}

class Playlists extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();

  /// How the songs are shown. The saved order stays the manual one.
  TextColumn get sort => text().withDefault(const Constant('manual'))();
}

/// A song of a playlist. It is known by its file, so that it comes back if the
/// file disappears for a while.
class Entries extends Table {
  IntColumn get playlist =>
      integer().references(Playlists, #id, onDelete: KeyAction.cascade)();

  /// Relative when the file is in the application's folder, which iOS moves.
  TextColumn get path => text()();
  IntColumn get position => integer()();

  @override
  Set<Column> get primaryKey => {playlist, path};
}

class Tags extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();

  /// Name without capitals or accents, to avoid duplicates.
  TextColumn get lookup => text().unique()();
}

class SongTags extends Table {
  IntColumn get tag =>
      integer().references(Tags, #id, onDelete: KeyAction.cascade)();
  TextColumn get path => text()();

  @override
  Set<Column> get primaryKey => {tag, path};
}

class Comments extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get path => text()();
  TextColumn get body => text()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
}

class Markers extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get path => text()();
  IntColumn get position => integer()();
  TextColumn get label => text()();
}

/// One row each time a song was heard long enough.
class Listens extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get path => text()();
  TextColumn get title => text()();
  TextColumn get artist => text()();
  IntColumn get durationMs => integer()();
  IntColumn get playedAt => integer()();
}

@DriftDatabase(
  tables: [
    Songs,
    Playlists,
    Entries,
    Tags,
    SongTags,
    Comments,
    Markers,
    Listens,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'retro_phalene'));

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(songs, songs.year);
        await m.createTable(playlists);
        await m.createTable(entries);
        // Every file is read again, to learn its year.
        await customStatement('UPDATE songs SET modified = -1');
      }
      if (from < 3) {
        for (final TableInfo table in [
          tags,
          songTags,
          comments,
          markers,
          listens,
        ]) {
          await m.createTable(table);
        }
      }
    },
    beforeOpen: (_) => customStatement('PRAGMA foreign_keys = ON'),
  );
}
