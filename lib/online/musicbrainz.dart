// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

/// musicbrainz.org within its rules: who is asking, one request a second.
library;

import '../i18n.dart';
import 'dart:convert';
import 'dart:io';

import '../edit/tags.dart';
import 'web.dart';

const _agent =
    'PhaleneMusic/1.0 ( https://github.com/Lepidopterae1201/retro-flutter )';

DateTime _last = DateTime(0);

String quote(String text) =>
    '"${text.replaceAll(RegExp(r'["\\]'), ' ').trim()}"';

Future<Map<String, dynamic>> _search(String kind, String query) async {
  final url = Uri.https('musicbrainz.org', '/ws/2/$kind', {
    'query': query,
    'fmt': 'json',
    'limit': '20',
  });
  // A busy server (503) is asked again, after longer and longer pauses.
  for (var attempt = 1; ; attempt++) {
    final wait = _last
        .add(Duration(milliseconds: 1100 * attempt))
        .difference(DateTime.now());
    if (wait > Duration.zero) await Future<void>.delayed(wait);
    _last = DateTime.now();
    try {
      return jsonDecode(await downloadText(url, agent: _agent))
          as Map<String, dynamic>;
    } on HttpException catch (e) {
      if (!e.message.contains('503') || attempt == 5) rethrow;
    }
  }
}

List<Map<String, dynamic>> _list(dynamic value) =>
    ((value ?? []) as List).cast();

String artistCredit(Map<String, dynamic> json) => [
  for (final c in _list(json['artist-credit']))
    '${c['name'] ?? ''}${c['joinphrase'] ?? ''}',
].join();

String _year(dynamic date) {
  final text = (date ?? '') as String;
  return text.length < 4 ? '' : text.substring(0, 4);
}

/// Badly tagged downloads often have "Artist - Title" as title and no artist.
(String, String) guess(String title, String artist) {
  if (artist.isNotEmpty && !artist.toLowerCase().contains('unknown')) {
    return (title, artist);
  }
  final dash = title.indexOf(' - ');
  return dash < 0
      ? (title, '')
      : (title.substring(dash + 3).trim(), title.substring(0, dash).trim());
}

/// One way a song is known, per album it is on: same length first, then
/// studio albums before singles, and those before compilations and lives.
List<Map<Field, String>> parseTracks(Map<String, dynamic> json, int duration) {
  final found = <(int, int, String, Map<Field, String>)>[];
  for (final recording in _list(json['recordings'])) {
    final artist = artistCredit(recording);
    final length = (recording['length'] ?? 0) as int;
    final gap = length > 0 ? (length - duration).abs() ~/ 5000 : 100;
    for (final release in _list(recording['releases'])) {
      final group = (release['release-group'] ?? {}) as Map;
      final kind = group['secondary-types'] != null
          ? 2
          : (group['primary-type'] == tr('Album') ? 0 : 1);
      final media = _list(release['media']);
      final tracks = media.isEmpty ? [] : _list(media.first['track']);
      final number = tracks.isEmpty ? '' : '${tracks.first['number'] ?? ''}';
      final owner = artistCredit(release);
      final year = _year(release['date']);
      found.add((
        gap,
        kind,
        year.isEmpty ? '9999' : year,
        {
          Field.title: (recording['title'] ?? '') as String,
          Field.artist: artist,
          Field.album: (release['title'] ?? '') as String,
          Field.albumArtist: owner.isEmpty ? artist : owner,
          Field.year: year,
          Field.track: int.tryParse(number) == null ? '' : number,
        },
      ));
    }
  }
  found.sort(
    (a, b) => a.$1 != b.$1
        ? a.$1 - b.$1
        : (a.$2 != b.$2 ? a.$2 - b.$2 : a.$3.compareTo(b.$3)),
  );
  final seen = <(String?, String?, String?)>{};
  return [
    for (final (_, _, _, info) in found)
      if (seen.add((info[Field.album], info[Field.artist], info[Field.year])))
        info,
  ].take(15).toList();
}

/// [duration] in milliseconds puts the matching recordings first.
Future<List<Map<Field, String>>> searchTracks(
  String title,
  String artist,
  int duration,
) async {
  final (song, by) = guess(title, artist);
  if (song.isEmpty) return [];
  final query =
      'recording:${quote(song)}'
      '${by.isEmpty ? '' : ' AND artist:${quote(by)}'}';
  return parseTracks(await _search('recording', query), duration);
}

/// An album as MusicBrainz knows it; its picture, if any, is on the Cover Art
/// Archive.
class CoverResult {
  const CoverResult(this.id, this.title, this.artist, this.year);

  final String id, title, artist, year;

  Uri _picture(int size) =>
      Uri.https('coverartarchive.org', '/release-group/$id/front-$size');

  Uri get thumbnail => _picture(250);

  Uri get image => _picture(1200);
}

List<CoverResult> parseAlbums(Map<String, dynamic> json) => [
  for (final g in _list(json['release-groups']))
    CoverResult(
      g['id'] as String,
      (g['title'] ?? '') as String,
      artistCredit(g),
      _year(g['first-release-date']),
    ),
];

List<CoverResult> _fromRecordings(Map<String, dynamic> json) {
  final seen = <String>{};
  return [
    for (final recording in _list(json['recordings']))
      for (final release in _list(recording['releases']))
        if (release['release-group'] case final Map<String, dynamic> group)
          if (seen.add(group['id'] as String))
            CoverResult(
              group['id'] as String,
              (group['title'] ?? '') as String,
              artistCredit(recording),
              _year(release['date']),
            ),
  ].take(20).toList();
}

/// The album first; the song's title finds the albums it is on otherwise.
Future<List<CoverResult>> searchCovers(
  String album,
  String song,
  String artist,
) async {
  final by = artist.isEmpty ? '' : ' AND artist:${quote(artist)}';
  if (album.isNotEmpty) {
    final found = parseAlbums(
      await _search('release-group', 'releasegroup:${quote(album)}$by'),
    );
    if (found.isNotEmpty) return found;
  }
  if (song.isEmpty) return [];
  return _fromRecordings(
    await _search('recording', 'recording:${quote(song)}$by'),
  );
}
