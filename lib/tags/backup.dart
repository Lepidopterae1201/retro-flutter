// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/artist_images.dart';
import '../data/database.dart';
import '../data/m3u.dart';
import '../data/playlists.dart';
import '../lyrics/store.dart';
import '../radio/stations.dart';
import '../spoken/spoken.dart';
import 'annotations.dart';
import 'export.dart';
import 'settings.dart';

/// What a backup brought in.
class Imported {
  int tags = 0, comments = 0, markers = 0, listens = 0, playlists = 0;
  int images = 0, lyrics = 0, stations = 0, positions = 0;

  /// Settings brought back, which show after a restart.
  int settings = 0;

  /// Files named by the backup that are not in the library.
  final missing = <String>{};
}

String _unescape(String text) => text.replaceAllMapped(
  RegExp(r'&(quot|amp|lt|gt|apos|#\d+);'),
  (m) => switch (m[1]!) {
    'quot' => '"',
    'amp' => '&',
    'lt' => '<',
    'gt' => '>',
    'apos' => "'",
    final code => String.fromCharCode(int.parse(code.substring(1))),
  },
);

/// A text entry of an Android preferences file.
String? preference(String xml, String name) {
  final found = RegExp(
    '<string name="$name">(.*?)</string>',
    dotAll: true,
  ).firstMatch(xml);
  return found == null ? null : _unescape(found[1]!);
}

/// Merges a backup of this application or of the Android one into this one. Nothing
/// existing is removed, and importing twice adds nothing.
Future<Imported> importBackup(
  List<int> bytes, {
  required List<Song> songs,
  required Annotations annotations,
  required PlaylistStore playlists,
  required ArtistSettings artists,
  required ArtistImages images,
  required LyricsStore lyrics,
  required Favourites favourites,
  required Spoken spoken,
  SharedPreferences? preferences,
}) async {
  final archive = ZipDecoder().decodeBytes(bytes);
  final result = Imported();
  final database = annotations.database;
  final paths = [for (final s in songs) s.path];
  final known = paths.toSet();
  final found = <String, String>{};

  // The same file if it is there, the closest namesake otherwise. A file that
  // cannot be found keeps its old path: its data is not lost.
  String local(String path) => found.putIfAbsent(path, () {
    if (known.contains(path)) return path;
    final match = matchM3u([path], paths);
    if (match.isNotEmpty) return match.first;
    result.missing.add(path);
    return path;
  });

  String? read(ArchiveFile file) =>
      utf8.decode(file.content as List<int>, allowMalformed: true);

  await database.transaction(() async {
    for (final file in archive.files.where((f) => f.isFile)) {
      if (file.name == 'annotations.json') {
        final data = jsonDecode(read(file)!) as Map<String, dynamic>;
        List<Map<String, dynamic>> list(String name) =>
            ((data[name] ?? []) as List).cast();

        final before = (await database.select(database.tags).get()).length;
        final ids = <int, int>{
          for (final t in list('tags'))
            t['id'] as int: await annotations.tag(t['name'] as String),
        };
        result.tags =
            (await database.select(database.tags).get()).length - before;
        for (final l in list('songTags')) {
          final id = ids[l['tagId']];
          if (id != null) {
            await annotations.link(id, local(l['path'] as String));
          }
        }

        final comments = {
          for (final c in await database.select(database.comments).get())
            (c.path, c.createdAt, c.body),
        };
        for (final c in list('comments')) {
          final path = annotations.key(local(c['path'] as String));
          final value = (path, c['createdAt'] as int, c['text'] as String);
          if (!comments.add(value)) continue;
          await database
              .into(database.comments)
              .insert(
                CommentsCompanion.insert(
                  path: path,
                  body: value.$3,
                  createdAt: value.$2,
                  updatedAt: c['updatedAt'] as int,
                ),
              );
          result.comments++;
        }

        final markers = {
          for (final m in await database.select(database.markers).get())
            (m.path, m.position, m.label),
        };
        for (final m in list('markers')) {
          final file = local(m['path'] as String);
          final value = (
            annotations.key(file),
            m['position'] as int,
            m['label'] as String,
          );
          if (!markers.add(value)) continue;
          await annotations.addMarker(file, value.$2, value.$3);
          result.markers++;
        }

        final listens = {
          for (final l in await database.select(database.listens).get())
            (l.path, l.playedAt),
        };
        for (final l in list('listens')) {
          final file = local(l['path'] as String);
          final at = l['playedAt'] as int;
          if (!listens.add((annotations.key(file), at))) continue;
          await annotations.addListen(
            file,
            title: l['title'] as String,
            artist: l['artist'] as String,
            durationMs: l['duration'] as int,
            playedAt: at,
          );
          result.listens++;
        }
      } else if (file.name == 'flutter.json') {
        final data = jsonDecode(read(file)!) as Map<String, dynamic>;
        for (final saved in (data['playlists'] as List).cast<Map>()) {
          final name = saved['name'] as String;
          final same = await (database.select(
            database.playlists,
          )..where((l) => l.name.equals(name))).get();
          final int id;
          if (same.isEmpty) {
            id = await playlists.create(name);
            await playlists.sortBy(
              id,
              PlaylistSort.of(saved['sort'] as String),
            );
          } else {
            id = same.first.id;
          }
          await playlists.add(
            id,
            (saved['paths'] as List).cast<String>().map(local),
          );
          result.playlists++;
        }
      } else if (file.name.startsWith('Playlists/')) {
        final name = p.posix.basenameWithoutExtension(file.name);
        // Missing files are kept: they show up if they are copied later.
        final songs = readM3u(read(file)!).map(local).toList();
        final same = await (database.select(
          database.playlists,
        )..where((l) => l.name.equals(name))).get();
        final id = same.isEmpty ? await playlists.create(name) : same.first.id;
        await playlists.add(id, songs);
        result.playlists++;
      }
    }
  });

  // Outside the transaction: preferences are not part of it.
  for (final file in archive.files) {
    if (file.name == 'flutter.json' && preferences != null) {
      final data = jsonDecode(read(file)!) as Map<String, dynamic>;
      final settings = data['settings'] as Map<String, dynamic>;
      for (final MapEntry(:key, :value) in settings.entries) {
        // What was already chosen here is kept.
        if (!savedSettings.contains(key) || preferences.containsKey(key)) {
          continue;
        }
        final paths = const {
          'excluded_folders',
          'allowed_folders',
          'hidden_songs',
        }.contains(key);
        await switch (value) {
          bool v => preferences.setBool(key, v),
          num v when key == 'eq_boost' => preferences.setDouble(
            key,
            v.toDouble(),
          ),
          int v => preferences.setInt(key, v),
          String v => preferences.setString(key, v),
          List v => preferences.setStringList(key, [
            // Hidden songs follow their file; folders keep their path.
            for (final e in v.cast<String>())
              paths && key == 'hidden_songs' ? local(e) : e,
          ]),
          _ => Future.value(false),
        };
        result.settings++;
      }
    } else if (file.isFile && file.name.startsWith('flutter/artist_images/')) {
      final target = File(
        p.join(images.folder.path, p.posix.basename(file.name)),
      );
      if (!target.existsSync()) {
        await images.folder.create(recursive: true);
        await target.writeAsBytes(file.content as List<int>);
        if (!target.path.endsWith('.none')) result.images++;
      }
    }
  }
  for (final file in archive.files) {
    if (file.isFile && file.name.endsWith('_preferences.xml')) {
      final xml = read(file)!;
      final overrides = preference(xml, 'artist_separator_overrides');
      artists.merge(
        preference(xml, 'artist_separators'),
        overrides == null
            ? {}
            : Map<String, String>.from(jsonDecode(overrides) as Map),
      );
    }
  }
  // After the separators: they decide which artists there are.
  final split = artists.splitter();
  final names = <String, String>{
    for (final s in songs)
      for (final name in [s.artist, ...split(s.artist, s.title)])
        if (name.isNotEmpty) androidName(name): name,
  };
  for (final file in archive.files.where((f) => f.isFile)) {
    final wanted = file.name.startsWith('artistImages/')
        ? androidArtist(file.name)
        : null;
    final name = names[wanted];
    // A picture chosen here is kept.
    if (name != null && images.chosen(name) == null) {
      await images.set(name, file.content as List<int>);
      result.images++;
    }
  }
  for (final file in archive.files.where((f) => f.isFile)) {
    if (file.name.startsWith('lyrics/') &&
        lyrics.restore(file.name, file.content as List<int>)) {
      result.lyrics++;
    }
  }
  for (final file in archive.files.where((f) => f.isFile)) {
    if (file.name == 'radio.json') {
      result.stations = favourites.merge(Station.list(read(file)!));
    } else if (file.name == 'spoken.json') {
      result.positions = spoken.restore(read(file)!, local);
    }
  }
  return result;
}
