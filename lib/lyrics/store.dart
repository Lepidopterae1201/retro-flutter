// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

/// Lyrics kept by the application: the music files are not modified. Named like
/// those of the Android application, so that its backups can be read.
library;

import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:path/path.dart' as p;

class Line {
  const Line(this.at, this.text);

  final Duration at;
  final String text;
}

final _stamp = RegExp(r'\[(\d+):(\d\d?)(?:[.:](\d{1,3}))?\]');

/// The timed lines of an LRC text, in order; empty if it has no time.
List<Line> parseLrc(String text) {
  final lines = <Line>[];
  for (final raw in text.split('\n')) {
    final stamps = <Duration>[];
    var rest = raw.trim();
    // A line sung several times starts with several times.
    for (
      var m = _stamp.matchAsPrefix(rest);
      m != null;
      m = _stamp.matchAsPrefix(rest)
    ) {
      stamps.add(
        Duration(
          minutes: int.parse(m[1]!),
          seconds: int.parse(m[2]!),
          milliseconds: int.parse((m[3] ?? '0').padRight(3, '0')),
        ),
      );
      rest = rest.substring(m.end);
    }
    lines.addAll(stamps.map((at) => Line(at, rest.trim())));
  }
  return lines..sort((a, b) => a.at.compareTo(b.at));
}

String lyricsName(String title, String artist) {
  final name = '$title - $artist'.replaceAll(
    RegExp(r'[\\/:*?"<>|\x00-\x1f\x7f]'),
    '_',
  );
  return name.length > 80 ? name.substring(0, 80) : name;
}

class LyricsStore {
  LyricsStore(this.folder);

  final Directory folder;

  File _file(String title, String artist, String extension) =>
      File(p.join(folder.path, '${lyricsName(title, artist)}.$extension'));

  /// Chosen in the application, else beside the music, else inside it.
  String? of(String path, String title, String artist) {
    for (final file in [
      _file(title, artist, 'lrc'),
      _file(title, artist, 'txt'),
      File(p.setExtension(path, '.lrc')),
    ]) {
      try {
        if (file.existsSync()) return file.readAsStringSync();
      } on FileSystemException {
        // Unreadable: look further.
      }
    }
    try {
      final inside = readMetadata(File(path)).lyrics;
      return inside == null || inside.trim().isEmpty ? null : inside;
    } catch (_) {
      return null;
    }
  }

  /// Milliseconds added to every time of the lyrics of a song: positive makes
  /// them come later, negative sooner.
  int offset(String title, String artist) {
    try {
      return int.parse(
        _file(title, artist, 'offset').readAsStringSync().trim(),
      );
    } catch (_) {
      return 0;
    }
  }

  void setOffset(String title, String artist, int millis) {
    final file = _file(title, artist, 'offset');
    if (millis == 0) {
      if (file.existsSync()) file.deleteSync();
      return;
    }
    folder.createSync(recursive: true);
    file.writeAsStringSync('$millis');
  }

  bool kept(String title, String artist) =>
      _file(title, artist, 'lrc').existsSync() ||
      _file(title, artist, 'txt').existsSync();

  void save(String title, String artist, String text) {
    remove(title, artist);
    folder.createSync(recursive: true);
    _file(
      title,
      artist,
      parseLrc(text).isEmpty ? 'txt' : 'lrc',
    ).writeAsStringSync(text);
  }

  void remove(String title, String artist) {
    for (final extension in ['lrc', 'txt', 'offset']) {
      final file = _file(title, artist, extension);
      if (file.existsSync()) file.deleteSync();
    }
  }

  /// Restores one backed up file; lyrics already there are kept.
  bool restore(String name, List<int> bytes) {
    if (!['.lrc', '.txt', '.offset'].any(name.endsWith)) return false;
    final target = File(p.join(folder.path, p.posix.basename(name)));
    if (target.existsSync()) return false;
    folder.createSync(recursive: true);
    target.writeAsBytesSync(bytes);
    return true;
  }

  /// The lyrics follow a song whose title or artist changed.
  void renamed(String title, String artist, String newTitle, String newArtist) {
    for (final extension in ['lrc', 'txt', 'offset']) {
      final old = _file(title, artist, extension);
      final next = _file(newTitle, newArtist, extension);
      if (old.path != next.path && old.existsSync() && !next.existsSync()) {
        old.renameSync(next.path);
      }
    }
  }
}
