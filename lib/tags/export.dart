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
import '../data/playlists.dart';
import '../lyrics/store.dart';
import '../radio/stations.dart';
import '../spoken/spoken.dart';
import 'annotations.dart';

/// The settings a backup carries.
const savedSettings = {
  'nav_order', 'nav_hidden', 'accent', 'theme_mode', 'excluded_folders', //
  'allowed_folders', 'hidden_songs', 'minimum_seconds', 'search_history',
  'auto_download_images_policy', 'jam_name', 'artist_separators',
  'artist_separator_overrides', 'language', 'sort_songs', 'sort_albums',
  'sort_artists', 'sort_folders', 'sort_playlists', 'sort_liked', 'crossfade',
  'crossfade_last', 'sleep_minutes', 'sleep_finish', 'smart_lists', 'eq_on',
  'eq_gains', 'eq_boost', 'resume_on_device',
  'silence_end', 'silence_start', 'silence_careful', 'normalize_volume',
  'auto_backup', 'auto_backup_folder',
};

/// Everything the application knows, music files aside. Annotations, radios,
/// lyrics and reading positions are shaped like those of the Android backup, so
/// that one importer reads both.
Future<List<int>> exportBackup({
  required Annotations annotations,
  required PlaylistStore playlists,
  required ArtistImages images,
  required LyricsStore lyrics,
  required Favourites favourites,
  required Spoken spoken,
  required SharedPreferences preferences,
}) async {
  final archive = Archive();
  void add(String name, List<int> bytes) =>
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
  void json(String name, Object value) =>
      add(name, utf8.encode(jsonEncode(value)));
  final database = annotations.database;
  String full(String key) => annotations.path(key);

  json('annotations.json', {
    'tags': [
      for (final t in await database.select(database.tags).get())
        {'id': t.id, 'name': t.name},
    ],
    'songTags': [
      for (final l in await database.select(database.songTags).get())
        {'tagId': l.tag, 'path': full(l.path)},
    ],
    'comments': [
      for (final c in await database.select(database.comments).get())
        {
          'path': full(c.path),
          'text': c.body,
          'createdAt': c.createdAt,
          'updatedAt': c.updatedAt,
        },
    ],
    'markers': [
      for (final m in await database.select(database.markers).get())
        {'path': full(m.path), 'position': m.position, 'label': m.label},
    ],
    'listens': [
      for (final l in await database.select(database.listens).get())
        {
          'path': full(l.path),
          'title': l.title,
          'artist': l.artist,
          'duration': l.durationMs,
          'playedAt': l.playedAt,
        },
    ],
  });
  json('flutter.json', {
    'playlists': [
      for (final (list, _) in await playlists.watchAll().first)
        {
          'name': list.name,
          'sort': list.sort,
          'paths': await playlists.watchPaths(list.id).first,
        },
    ],
    'settings': {
      for (final key in savedSettings)
        if (preferences.containsKey(key)) key: preferences.get(key),
    },
  });
  add(
    'radio.json',
    utf8.encode(jsonEncode([for (final s in favourites.all) s.toJson()])),
  );
  add('spoken.json', utf8.encode(spoken.export()));

  Future<void> folder(
    Directory from,
    String prefix,
    bool Function(File) keep,
  ) async {
    if (!from.existsSync()) return;
    for (final file in from.listSync().whereType<File>().where(keep)) {
      add('$prefix/${p.basename(file.path)}', await file.readAsBytes());
    }
  }

  await folder(lyrics.folder, 'lyrics', (_) => true);
  // Chosen and refused pictures; downloaded ones can be found again.
  await folder(
    images.folder,
    'flutter/artist_images',
    (f) => !f.path.endsWith('.web'),
  );
  return ZipEncoder().encode(archive);
}
