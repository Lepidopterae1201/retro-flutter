// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import '../i18n.dart';
import 'package:path/path.dart' as p;

import 'database.dart';

String get unknownAlbum => tr('Album inconnu');
String get unknownArtist => tr('Artiste inconnu');

/// A named set of songs: an album, an artist or a folder.
class Group {
  Group(this.key, this.title, this.subtitle, this.songs);

  /// Tells groups apart: a song of several artists is in several groups.
  final String key;

  final String title, subtitle;
  final List<Song> songs;
}

int _byName(Group a, Group b) =>
    a.title.toLowerCase().compareTo(b.title.toLowerCase());

String artistOf(Song song) => song.artist.isEmpty ? unknownArtist : song.artist;

/// Songs of an album are in disc then track order. Two albums with the same
/// name by different album artists stay apart.
List<Group> albums(Iterable<Song> songs) {
  final found = <(String, String), List<Song>>{};
  for (final song in songs) {
    found
        .putIfAbsent((
          song.album.toLowerCase(),
          song.albumArtist.toLowerCase(),
        ), () => [])
        .add(song);
  }
  return [
    for (final list in found.values)
      () {
        list.sort((a, b) {
          final disc = a.disc.compareTo(b.disc);
          return disc != 0 ? disc : a.track.compareTo(b.track);
        });
        final first = list.first;
        final artists = list.map(artistOf).toSet();
        return Group(
          '${first.album}\n${first.albumArtist}'.toLowerCase(),
          first.album.isEmpty ? unknownAlbum : first.album,
          first.albumArtist.isNotEmpty
              ? first.albumArtist
              : artists.length == 1
              ? artists.first
              : tr('Artistes variés'),
          list,
        );
      }(),
  ]..sort(_byName);
}

List<Group> _by(
  Iterable<Song> songs,
  String Function(Song) name,
  String Function(String, List<Song>) title,
) {
  final found = <String, List<Song>>{};
  for (final song in songs) {
    found.putIfAbsent(name(song), () => []).add(song);
  }
  return [
    for (final entry in found.entries)
      Group(
        entry.key,
        title(entry.key, entry.value),
        count(entry.value.length),
        entry.value,
      ),
  ]..sort(_byName);
}

String count(int songs) => tr(songs > 1 ? '{0} titres' : '{0} titre', [songs]);

/// One entry for each artist, whatever the capitals. [split] finds the artists
/// of a song that has several.
List<Group> artists(
  Iterable<Song> songs, [
  List<String> Function(Song)? split,
]) {
  final found = <String, (String, List<Song>)>{};
  for (final song in songs) {
    for (final name in split?.call(song) ?? [artistOf(song)]) {
      final shown = name.isEmpty ? unknownArtist : name;
      found.putIfAbsent(shown.toLowerCase(), () => (shown, [])).$2.add(song);
    }
  }
  return [
    for (final entry in found.entries)
      Group(
        entry.key,
        entry.value.$1,
        count(entry.value.$2.length),
        entry.value.$2,
      ),
  ]..sort(_byName);
}

List<Group> folders(Iterable<Song> songs) =>
    _by(songs, (s) => p.dirname(s.path), (path, _) => p.basename(path));

/// Without capitals or French accents, to search.
String fold(String text) {
  const from = 'àâäáãéèêëíìîïóòôöõúùûüçñÿ';
  const to = 'aaaaaeeeeiiiiooooouuuucny';
  return text.toLowerCase().split('').map((c) {
    final i = from.indexOf(c);
    return i < 0 ? c : to[i];
  }).join();
}

/// Songs where every word of [query] appears in the title, artist or album,
/// and those in [annotated], found by their tags or comments.
List<Song> search(
  Iterable<Song> songs,
  String query, [
  Set<String> annotated = const {},
]) {
  final words = fold(query).split(' ').where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return [];
  return songs.where((s) {
    final text = fold('${s.title} ${s.artist} ${s.album}');
    return annotated.contains(s.path) || words.every(text.contains);
  }).toList();
}
