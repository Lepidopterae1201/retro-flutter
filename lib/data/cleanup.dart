// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'database.dart';
import 'grouping.dart';

/// Songs that look like the same recording: same title and artist, lasting
/// the same within [tolerance]. Only groups of two or more are returned.
List<List<Song>> duplicates(
  Iterable<Song> songs, {
  Duration tolerance = const Duration(seconds: 3),
}) {
  final byName = <String, List<Song>>{};
  for (final song in songs) {
    final title = fold(song.title).trim();
    if (title.isEmpty) continue;
    byName
        .putIfAbsent('$title\n${fold(song.artist).trim()}', () => [])
        .add(song);
  }
  final found = <List<Song>>[];
  for (final same in byName.values) {
    if (same.length < 2) continue;
    same.sort((a, b) => a.durationMs.compareTo(b.durationMs));
    // Close durations are chained, so a 3:00, 3:02 and 3:04 go together.
    var group = [same.first];
    void close() {
      if (group.length > 1) found.add(group);
    }

    for (final song in same.skip(1)) {
      if (song.durationMs - group.last.durationMs <= tolerance.inMilliseconds) {
        group.add(song);
      } else {
        close();
        group = [song];
      }
    }
    close();
  }
  return found
    ..sort((a, b) => fold(a.first.title).compareTo(fold(b.first.title)));
}

/// What a song lacks, among artist, album, genre and year.
List<String> missingTags(Song song) => [
  if (song.artist.trim().isEmpty) 'artist',
  if (song.album.trim().isEmpty) 'album',
  if (song.genre.trim().isEmpty) 'genre',
  if (song.year == 0) 'year',
];
