// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

/// Rules of tags, artists, markers and statistics, as in the Android version.
library;

import '../data/grouping.dart';

/// Lowercase without accents: "Crème" and "creme" give the same key.
String normalize(String text) => fold(text.trim());

const defaultSeparators = '&';

const _feat = r'(?:featuring|feat\.|feat(?=\s)|ft\.)';
final _artistFeat = RegExp(
  '\\s*[(\\[]?\\s*\\b$_feat\\s*',
  caseSensitive: false,
);
final _bracketedFeat = RegExp(
  '[(\\[]\\s*$_feat\\s*([^)\\]]+)[)\\]]',
  caseSensitive: false,
);
// Without brackets the dot is required, so "a feat of strength" is left alone.
final _trailingFeat = RegExp(
  r'\s(?:featuring|feat\.|ft\.)\s+(.+?)(?=\s*[(\[]|\s+-\s|$)',
  caseSensitive: false,
);

/// [separators] is a space separated list such as "& ,"; empty never splits.
List<String> split(String text, String separators) {
  final patterns = [
    for (final s in separators.split(RegExp(r'\s+')))
      if (s.isNotEmpty)
        // A word separator such as "x" or "and" must stand alone.
        RegExp(r'^\p{L}+$', unicode: true).hasMatch(s)
            ? '\\s+${RegExp.escape(s)}\\s+'
            : RegExp.escape(s),
  ];
  final parts = patterns.isEmpty
      ? [text]
      : text.split(RegExp(patterns.join('|'), caseSensitive: false));
  return [
    for (final part in parts)
      if (part.trim().isNotEmpty) part.trim(),
  ];
}

/// The raw credits of a song, each of which can be given its own separators:
/// the artist tag (minus its "feat." part) and every "feat." found.
List<String> credits(String artist, String title) {
  final fromArtist = [
    for (final part in artist.split(_artistFeat))
      part.trim().replaceFirst(RegExp(r'[)\]]+$'), '').trim(),
  ];
  var matches = _bracketedFeat.allMatches(title).toList();
  if (matches.isEmpty) matches = _trailingFeat.allMatches(title).toList();
  return {
    ...fromArtist,
    for (final m in matches) m.group(1)!.trim(),
  }.where((c) => c.isNotEmpty).toList();
}

/// The individual artists of a song.
List<String> artistsOf(
  String artist,
  String title, [
  String separators = defaultSeparators,
  Map<String, String> overrides = const {},
]) {
  final seen = <String>{};
  final found = [
    for (final credit in credits(artist, title))
      for (final name in split(credit, overrides[credit] ?? separators))
        if (seen.add(normalize(name))) name,
  ];
  return found.isEmpty ? [artist] : found;
}

String formatMarker(int millis) {
  final s = millis ~/ 1000;
  return [
    s ~/ 3600,
    s ~/ 60 % 60,
    s % 60,
  ].map((n) => '$n'.padLeft(2, '0')).join(':');
}

/// Reads "ss", "mm:ss" or "hh:mm:ss"; null if invalid.
int? parseMarker(String text) {
  final parts = text.trim().split(':');
  if (parts.length > 3) return null;
  var total = 0;
  for (final (i, part) in parts.indexed) {
    final n = int.tryParse(part);
    if (n == null || n < 0 || (i > 0 && n >= 60)) return null;
    total = total * 60 + n;
  }
  return total * 1000;
}

/// A playback counts after half of the song or four minutes.
bool isSignificant(Duration played, Duration duration) {
  if (duration <= Duration.zero) return false;
  final half = duration ~/ 2;
  const most = Duration(minutes: 4);
  return played >= (half < most ? half : most);
}

/// Most frequent first, then by name.
List<(String, int)> top(Iterable<String> names, [int limit = 10]) {
  final counts = <String, int>{};
  for (final name in names) {
    counts[name] = (counts[name] ?? 0) + 1;
  }
  final rows = [for (final e in counts.entries) (e.key, e.value)]
    ..sort((a, b) => a.$2 != b.$2 ? b.$2 - a.$2 : a.$1.compareTo(b.$1));
  return rows.take(limit).toList();
}

/// Listens for each day, or month, between [from] and [to], empty ones included.
List<(DateTime, int)> timeline(
  Iterable<DateTime> listens,
  DateTime from,
  DateTime to, {
  required bool byMonth,
}) {
  DateTime start(DateTime t) => DateTime(t.year, t.month, byMonth ? 1 : t.day);
  final counts = <DateTime, int>{};
  for (final t in listens) {
    counts[start(t)] = (counts[start(t)] ?? 0) + 1;
  }
  return [
    for (
      var slot = start(from);
      !slot.isAfter(to);
      slot = DateTime(
        slot.year,
        slot.month + (byMonth ? 1 : 0),
        slot.day + (byMonth ? 0 : 1),
      )
    )
      (slot, counts[slot] ?? 0),
  ];
}

/// Measures how long the current item was really heard.
class ListenCounter<T> {
  ListenCounter(this.onListen, [Stopwatch? watch])
    : _watch = watch ?? Stopwatch();

  final void Function(T) onListen;
  final Stopwatch _watch;
  T? _item;
  Duration _duration = Duration.zero;
  bool _taken = false;

  void playing(bool playing) {
    if (playing) {
      _watch.start();
    } else {
      _watch.stop();
      check();
    }
  }

  /// A new item, or the same one starting over.
  void begin(T? item, Duration duration) {
    check();
    _watch.reset();
    _item = item;
    _duration = duration;
    _taken = false;
  }

  /// The duration is sometimes only known once the file is open.
  void lasts(Duration duration) => _duration = duration;

  /// Counts the item, once, as soon as it was heard long enough.
  void check() {
    final item = _item;
    if (item == null || _taken || !isSignificant(_watch.elapsed, _duration)) {
      return;
    }
    _taken = true;
    onListen(item);
  }
}
