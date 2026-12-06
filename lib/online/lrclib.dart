// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

/// Lyrics from lrclib.net: free, without account. Only the title and the artist
/// are sent.
library;

import 'dart:convert';

import 'web.dart';

class LyricsResult {
  const LyricsResult(
    this.title,
    this.artist,
    this.album,
    this.seconds,
    this.synced,
    this.plain,
  );

  final String title, artist, album;
  final int seconds;
  final String? synced, plain;
}

final _noise = RegExp(
  r'\s*[(\[][^)\]]*\b(feat|ft|official|lyrics?|video|audio)\b[^)\]]*[)\]]',
  caseSensitive: false,
);

/// Drops what download sites and credits add to titles.
String cleanTitle(String title) {
  final clean = title.replaceAll(_noise, '').trim();
  return clean.isEmpty ? title : clean;
}

List<LyricsResult> parseLyrics(String json) {
  String? text(dynamic value) =>
      value is String && value.trim().isNotEmpty ? value : null;
  return [
    for (final r in (jsonDecode(json) as List).cast<Map<String, dynamic>>())
      if (text(r['syncedLyrics']) != null || text(r['plainLyrics']) != null)
        LyricsResult(
          (r['trackName'] ?? '') as String,
          (r['artistName'] ?? '') as String,
          (r['albumName'] ?? '') as String,
          ((r['duration'] ?? 0) as num).round(),
          text(r['syncedLyrics']),
          text(r['plainLyrics']),
        ),
  ];
}

/// Same length as the file first (timed lyrics then fit), timed before plain.
List<LyricsResult> rank(List<LyricsResult> results, int duration) {
  final seconds = duration ~/ 1000;
  int gap(LyricsResult r) => (r.seconds - seconds).abs();
  int score(LyricsResult r) =>
      (gap(r) > 3 ? 2 : 0) + (r.synced == null ? 1 : 0);
  final sorted = [...results]
    ..sort(
      (a, b) => score(a) != score(b) ? score(a) - score(b) : gap(a) - gap(b),
    );
  final seen = <String>{};
  return [
    for (final r in sorted)
      if (seen.add(r.synced ?? r.plain!)) r,
  ].take(15).toList();
}

Future<List<LyricsResult>> searchLyrics(
  String title,
  String artist,
  int duration,
) async {
  Future<List<LyricsResult>> ask(Map<String, String> query) async =>
      parseLyrics(
        await downloadText(Uri.https('lrclib.net', '/api/search', query)),
      );
  final clean = cleanTitle(title);
  var found = await ask({'track_name': clean, 'artist_name': artist});
  if (found.isEmpty) found = await ask({'q': '$clean $artist'});
  return rank(found, duration);
}
