// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:path/path.dart' as p;

const audioExtensions = {
  '.mp3',
  '.m4a',
  '.m4b',
  '.flac',
  '.ogg',
  '.opus',
  '.wav',
};

/// What a file says about itself.
class Found {
  Found({
    required this.path,
    required this.title,
    this.artist = '',
    this.album = '',
    this.albumArtist = '',
    this.genre = '',
    this.track = 0,
    this.disc = 0,
    this.durationMs = 0,
    this.year = 0,
    required this.size,
    required this.modified,
  });

  final String path, title, artist, album, albumArtist, genre;
  final int track, disc, durationMs, year, size, modified;
}

/// Size and date of a file, enough to tell whether to read it again.
typedef Stamp = ({int size, int modified});

class ScanResult {
  ScanResult(this.changed, this.gone);

  /// New or modified files.
  final List<Found> changed;

  /// Known paths that are no longer there.
  final List<String> gone;
}

/// Reads the tags of one file. A file with unreadable tags is still a song.
Found read(File file, FileStat stat) {
  final name = p.basenameWithoutExtension(file.path);
  try {
    final tags = readMetadata(file);
    String clean(String? text) => text?.trim() ?? '';
    final title = clean(tags.title);
    return Found(
      path: file.path,
      title: title.isEmpty ? name : title,
      artist: clean(tags.artist),
      album: clean(tags.album),
      albumArtist: clean(tags.albumArtist),
      genre: tags.genres.isEmpty ? '' : tags.genres.first.trim(),
      track: tags.trackNumber ?? 0,
      disc: tags.discNumber ?? 0,
      durationMs: tags.duration?.inMilliseconds ?? 0,
      year: tags.year?.year ?? 0,
      size: stat.size,
      modified: stat.modified.millisecondsSinceEpoch,
    );
  } catch (_) {
    return Found(
      path: file.path,
      title: name,
      size: stat.size,
      modified: stat.modified.millisecondsSinceEpoch,
    );
  }
}

/// All audio files under [folder], hidden folders and refused ones skipped.
Iterable<File> _audio(Directory folder) sync* {
  final List<FileSystemEntity> entries;
  try {
    entries = folder.listSync(followLinks: false);
  } on FileSystemException {
    return;
  }
  for (final entry in entries) {
    if (p.basename(entry.path).startsWith('.')) continue;
    if (entry is Directory) {
      yield* _audio(entry);
    } else if (entry is File &&
        audioExtensions.contains(p.extension(entry.path).toLowerCase())) {
      yield entry;
    }
  }
}

/// Compares [roots] with what is [known] and reads only what changed.
/// Blocking: run it in another isolate.
ScanResult scan(List<String> roots, Map<String, Stamp> known) {
  final seen = <String>{};
  final changed = <Found>[];
  for (final root in roots) {
    for (final file in _audio(Directory(root))) {
      if (!seen.add(file.path)) continue;
      final stat = file.statSync();
      final before = known[file.path];
      if (before == null ||
          before.size != stat.size ||
          before.modified != stat.modified.millisecondsSinceEpoch) {
        changed.add(read(file, stat));
      }
    }
  }
  return ScanResult(
    changed,
    known.keys.where((path) => !seen.contains(path)).toList(),
  );
}
