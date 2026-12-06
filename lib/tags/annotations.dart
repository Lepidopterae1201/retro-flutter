// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../data/database.dart';
import '../data/smart.dart';
import 'logic.dart';

const likedName = 'Favoris';

/// Tags, comments, markers and listens. They follow files, not library rows.
class Annotations {
  Annotations(this.database, this.home);

  final AppDatabase database;

  /// The application's folder: paths under it are stored relative to it.
  final String home;

  String key(String path) =>
      p.isWithin(home, path) ? p.relative(path, from: home) : path;

  String path(String key) => p.join(home, key);

  $TagsTable get _tags => database.tags;

  Stream<List<Tag>> watchTags() => (database.select(
    _tags,
  )..orderBy([(t) => OrderingTerm(expression: t.lookup)])).watch();

  Stream<List<SongTag>> watchLinks() =>
      database.select(database.songTags).watch();

  Stream<List<Comment>> watchComments(String file) =>
      (database.select(database.comments)
            ..where((c) => c.path.equals(key(file)))
            ..orderBy([(c) => OrderingTerm.desc(c.createdAt)]))
          .watch();

  Stream<List<Marker>> watchMarkers(String file) =>
      (database.select(database.markers)
            ..where((m) => m.path.equals(key(file)))
            ..orderBy([(m) => OrderingTerm(expression: m.position)]))
          .watch();

  Future<List<Listen>> listens() => database.select(database.listens).get();

  Stream<List<Listen>> watchListens() => (database.select(
    database.listens,
  )..orderBy([(l) => OrderingTerm.desc(l.playedAt)])).watch();

  static final likedLookup = normalize(likedName);

  /// Files with the heart.
  Stream<Set<String>> watchLiked() {
    final links = database.songTags;
    final query = database.select(links).join([
      innerJoin(_tags, _tags.id.equalsExp(links.tag)),
    ])..where(_tags.lookup.equals(likedLookup));
    return query.watch().map(
      (rows) => {for (final r in rows) path(r.readTable(links).path)},
    );
  }

  Future<void> setLiked(Iterable<String> files, bool liked) async {
    if (liked) return addTag(likedName, files);
    final found = await (database.select(
      _tags,
    )..where((t) => t.lookup.equals(likedLookup))).getSingleOrNull();
    if (found != null) await removeTag(found.id, files);
  }

  /// The tag of this name, whatever its capitals and accents, or a new one.
  Future<int> tag(String name) async {
    final lookup = normalize(name);
    final found = await (database.select(
      _tags,
    )..where((t) => t.lookup.equals(lookup))).getSingleOrNull();
    return found?.id ??
        await database
            .into(_tags)
            .insert(TagsCompanion.insert(name: name.trim(), lookup: lookup));
  }

  Future<void> link(int tag, String file) => database
      .into(database.songTags)
      .insert(
        SongTagsCompanion.insert(tag: tag, path: key(file)),
        mode: InsertMode.insertOrIgnore,
      );

  Future<void> addTag(String name, Iterable<String> files) =>
      database.transaction(() async {
        if (normalize(name).isEmpty) return;
        final id = await tag(name);
        for (final file in files) {
          await link(id, file);
        }
      });

  Future<void> removeTag(int tag, Iterable<String> files) =>
      (database.delete(database.songTags)..where(
            (l) => l.tag.equals(tag) & l.path.isIn(files.map(key).toList()),
          ))
          .go();

  /// False when another tag already has this name.
  Future<bool> renameTag(int id, String name) async {
    final lookup = normalize(name);
    final other = await (database.select(
      _tags,
    )..where((t) => t.lookup.equals(lookup))).getSingleOrNull();
    if (lookup.isEmpty || (other != null && other.id != id)) return false;
    await (database.update(_tags)..where((t) => t.id.equals(id))).write(
      TagsCompanion(name: Value(name.trim()), lookup: Value(lookup)),
    );
    return true;
  }

  Future<void> deleteTag(int id) =>
      (database.delete(_tags)..where((t) => t.id.equals(id))).go();

  Future<void> addComment(Iterable<String> files, String body) =>
      database.transaction(() async {
        final now = DateTime.now().millisecondsSinceEpoch;
        for (final file in files) {
          await database
              .into(database.comments)
              .insert(
                CommentsCompanion.insert(
                  path: key(file),
                  body: body,
                  createdAt: now,
                  updatedAt: now,
                ),
              );
        }
      });

  Future<void> editComment(Comment comment, String body) => database
      .update(database.comments)
      .replace(
        comment.copyWith(
          body: body,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );

  Future<void> deleteComment(Comment comment) =>
      database.delete(database.comments).delete(comment);

  Future<void> addMarker(String file, int position, String label) => database
      .into(database.markers)
      .insert(
        MarkersCompanion.insert(
          path: key(file),
          position: position,
          label: label,
        ),
      );

  Future<void> editMarker(Marker marker) =>
      database.update(database.markers).replace(marker);

  Future<void> deleteMarker(Marker marker) =>
      database.delete(database.markers).delete(marker);

  Future<void> addListen(
    String file, {
    required String title,
    required String artist,
    required int durationMs,
    int? playedAt,
  }) => database
      .into(database.listens)
      .insert(
        ListensCompanion.insert(
          path: key(file),
          title: title,
          artist: artist,
          durationMs: durationMs,
          playedAt: playedAt ?? DateTime.now().millisecondsSinceEpoch,
        ),
      );

  Future<void> clearListens() => database.delete(database.listens).go();

  /// Markers whose name contains [query], with the path of their file.
  Future<List<Marker>> markersMatching(String query) async {
    final wanted = normalize(query);
    if (wanted.isEmpty) return [];
    return [
      for (final m in await database.select(database.markers).get())
        if (normalize(m.label).contains(wanted)) m.copyWith(path: path(m.path)),
    ];
  }

  /// Files having a tag or a comment that contains [query].
  Future<Set<String>> matching(String query) async {
    final wanted = normalize(query);
    if (wanted.isEmpty) return {};
    final tags = {
      for (final t in await database.select(_tags).get())
        if (t.lookup.contains(wanted)) t.id,
    };
    return {
      for (final l in await database.select(database.songTags).get())
        if (tags.contains(l.tag)) path(l.path),
      for (final c in await database.select(database.comments).get())
        if (normalize(c.body).contains(wanted)) path(c.path),
    };
  }

  /// After a part of a file was cut away, markers follow their moment, and
  /// those of what disappeared go.
  Future<void> cut(String file, int? Function(int) move) =>
      database.transaction(() async {
        final all = await (database.select(
          database.markers,
        )..where((m) => m.path.equals(key(file)))).get();
        for (final marker in all) {
          final at = move(marker.position);
          if (at == null) {
            await deleteMarker(marker);
          } else if (at != marker.position) {
            await editMarker(marker.copyWith(position: at));
          }
        }
      });

  /// A file that moved takes its playlists and annotations with it.
  Future<void> moved(String from, String to) async {
    final old = key(from), now = key(to);
    for (final table in [
      'entries',
      'song_tags',
      'comments',
      'markers',
      'listens',
    ]) {
      await database.customUpdate(
        'UPDATE OR IGNORE $table SET path = ? WHERE path = ?',
        variables: [Variable(now), Variable(old)],
        updates: database.allTables.toSet(),
      );
    }
  }
}

/// Songs marked with the heart. They are those of a tag named "Favoris", so
/// that backups, searches and moved files already take care of them.
class Liked extends ChangeNotifier {
  Liked(this._notes) {
    _notes.watchLiked().listen((found) {
      paths = found;
      notifyListeners();
    });
  }

  final Annotations _notes;
  Set<String> paths = {};

  bool has(String path) => paths.contains(path);

  /// Marks every song when one of them is not yet, unmarks them otherwise.
  Future<void> toggle(Iterable<String> files) {
    final all = files.toList();
    final add = all.any((f) => !has(f));
    return _notes.setLiked(all, add);
  }
}

/// What the rules of smart playlists need to know.
extension SmartFacts on Annotations {
  Future<Facts> facts() async {
    final plays = <String, int>{};
    final last = <String, int>{};
    for (final l in await listens()) {
      final file = path(l.path);
      plays[file] = (plays[file] ?? 0) + 1;
      if (l.playedAt > (last[file] ?? 0)) last[file] = l.playedAt;
    }
    final names = {
      for (final t in await database.select(database.tags).get())
        t.id: t.lookup,
    };
    final tags = <String, Set<String>>{};
    for (final l in await database.select(database.songTags).get()) {
      final name = names[l.tag];
      if (name != null) (tags[path(l.path)] ??= {}).add(name);
    }
    return Facts(plays: plays, tags: tags, lastPlayed: last);
  }
}
