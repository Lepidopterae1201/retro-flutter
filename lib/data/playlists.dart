// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import '../i18n.dart';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import 'database.dart';
import 'grouping.dart';

enum PlaylistSort {
  manual('Ordre manuel'),
  title('Titre'),
  artist('Artiste'),
  album('Album'),
  genre('Genre'),
  year('Année'),
  duration('Durée');

  const PlaylistSort(this._label);

  final String _label;
  String get label => tr(_label);

  static PlaylistSort of(String name) =>
      values.firstWhere((s) => s.name == name, orElse: () => manual);

  /// Ignores capitals and accents; songs without the information come last.
  List<Song> apply(List<Song> songs) {
    int text(String a, String b) => a.isEmpty || b.isEmpty
        ? (a.isEmpty ? 1 : 0) - (b.isEmpty ? 1 : 0)
        : fold(a).compareTo(fold(b));
    final Comparator<Song> first;
    switch (this) {
      case manual:
        return songs;
      case title:
        first = (a, b) => 0;
      case artist:
        first = (a, b) => text(a.artist, b.artist);
      case album:
        first = (a, b) {
          final name = text(a.album, b.album);
          return name != 0 ? name : a.track.compareTo(b.track);
        };
      case genre:
        first = (a, b) => text(a.genre, b.genre);
      case year:
        first = (a, b) => b.year.compareTo(a.year);
      case duration:
        first = (a, b) => a.durationMs.compareTo(b.durationMs);
    }
    return [...songs]..sort((a, b) {
      final order = first(a, b);
      return order != 0 ? order : text(a.title, b.title);
    });
  }
}

/// The playlists and their songs.
class PlaylistStore {
  PlaylistStore(this.database, this.home);

  final AppDatabase database;

  /// The application's folder: paths under it are stored relative to it.
  final String home;

  String _key(String path) =>
      p.isWithin(home, path) ? p.relative(path, from: home) : path;

  /// By name, with the number of songs.
  Stream<List<(Playlist, int)>> watchAll() {
    final songs = database.entries.path.count();
    final query =
        database.select(database.playlists).join([
            leftOuterJoin(
              database.entries,
              database.entries.playlist.equalsExp(database.playlists.id),
            ),
          ])
          ..addColumns([songs])
          ..groupBy([database.playlists.id])
          ..orderBy([
            OrderingTerm(expression: database.playlists.name.lower()),
          ]);
    return query.watch().map(
      (rows) => [
        for (final r in rows)
          (r.readTable(database.playlists), r.read(songs) ?? 0),
      ],
    );
  }

  Stream<Playlist?> watch(int id) => (database.select(
    database.playlists,
  )..where((l) => l.id.equals(id))).watchSingleOrNull();

  /// Files of a playlist in manual order, missing ones included.
  Stream<List<String>> watchPaths(int id) => _entries(
    id,
  ).watch().map((rows) => [for (final e in rows) p.join(home, e.path)]);

  SimpleSelectStatement<$EntriesTable, Entry> _entries(int id) =>
      database.select(database.entries)
        ..where((e) => e.playlist.equals(id))
        ..orderBy([(e) => OrderingTerm(expression: e.position)]);

  Future<int> create(String name) => database
      .into(database.playlists)
      .insert(PlaylistsCompanion.insert(name: name));

  Future<void> _update(int id, PlaylistsCompanion values) => (database.update(
    database.playlists,
  )..where((l) => l.id.equals(id))).write(values);

  Future<void> rename(int id, String name) =>
      _update(id, PlaylistsCompanion(name: Value(name)));

  Future<void> sortBy(int id, PlaylistSort sort) =>
      _update(id, PlaylistsCompanion(sort: Value(sort.name)));

  Future<void> delete(int id) =>
      (database.delete(database.playlists)..where((l) => l.id.equals(id))).go();

  /// Adds at the end what is not there yet, and says how many.
  Future<int> add(int id, Iterable<String> paths) =>
      database.transaction(() async {
        final rows = await _entries(id).get();
        final known = {for (final e in rows) e.path};
        var position = rows.isEmpty ? 0 : rows.last.position + 1;
        var added = 0;
        for (final path in paths.map(_key)) {
          if (!known.add(path)) continue;
          await database
              .into(database.entries)
              .insert(
                EntriesCompanion.insert(
                  playlist: id,
                  path: path,
                  position: position++,
                ),
              );
          added++;
        }
        return added;
      });

  Future<void> remove(int id, String path) => (database.delete(
    database.entries,
  )..where((e) => e.playlist.equals(id) & e.path.equals(_key(path)))).go();

  /// Moves [path] where [target] is. Missing files keep their place.
  Future<void> move(int id, String path, String target) =>
      database.transaction(() async {
        final order = [for (final e in await _entries(id).get()) e.path];
        final from = order.indexOf(_key(path));
        final to = order.indexOf(_key(target));
        if (from < 0 || to < 0) return;
        order.insert(to, order.removeAt(from));
        for (final (i, moved) in order.indexed) {
          await (database.update(database.entries)
                ..where((e) => e.playlist.equals(id) & e.path.equals(moved)))
              .write(EntriesCompanion(position: Value(i)));
        }
      });
}
