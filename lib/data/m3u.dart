// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'package:path/path.dart' as p;

import 'database.dart';

String writeM3u(List<Song> songs) => [
  '#EXTM3U',
  for (final s in songs) ...[
    '#EXTINF:${s.durationMs ~/ 1000},'
        '${s.artist.isEmpty ? '' : '${s.artist} - '}${s.title}',
    s.path,
  ],
  '',
].join('\n');

/// The files an M3U names, as written in it.
List<String> readM3u(String text) => [
  for (final line in text.replaceFirst('﻿', '').split('\n'))
    if (line.trim().isNotEmpty && !line.trim().startsWith('#')) line.trim(),
];

List<String> _parts(String path) {
  var clean = path.replaceAll('\\', '/');
  if (clean.startsWith('file://')) {
    try {
      clean = Uri.parse(clean).toFilePath(windows: false);
    } catch (_) {
      // Kept as written.
    }
  }
  return p.posix.split(p.posix.normalize(clean.toLowerCase()));
}

/// Finds each line among [paths]. A list often comes from another device, so
/// the file with the most folders in common at the end wins.
List<String> matchM3u(List<String> lines, Iterable<String> paths) {
  final byName = <String, List<(String, List<String>)>>{};
  for (final path in paths) {
    final parts = _parts(path);
    byName.putIfAbsent(parts.last, () => []).add((path, parts));
  }
  final found = <String>[];
  for (final line in lines) {
    final wanted = _parts(line);
    String? best;
    var score = 0;
    for (final (path, parts)
        in byName[wanted.last] ?? const <(String, List<String>)>[]) {
      var same = 0;
      while (same < parts.length &&
          same < wanted.length &&
          parts[parts.length - 1 - same] == wanted[wanted.length - 1 - same]) {
        same++;
      }
      if (same > score) (best, score) = (path, same);
    }
    if (best != null) found.add(best);
  }
  return found;
}
