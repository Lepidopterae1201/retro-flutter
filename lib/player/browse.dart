// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import '../i18n.dart';
import 'package:audio_service/audio_service.dart';

import '../data/database.dart';
import '../data/grouping.dart';
import '../data/smart.dart';
import '../tags/annotations.dart';
import '../ui/common.dart';
import 'handler.dart';

/// Android Auto and the like show at most a few hundred entries.
const _most = 300;

MediaItem _folder(String id, String title, [String? subtitle]) =>
    MediaItem(id: id, title: title, artist: subtitle, playable: false);

/// The library as a tree for the car: the root, then lists, then songs.
Future<List<MediaItem>> browse(App app, String parent) async {
  final songs = [
    for (final s in app.filters.apply(await app.library.watchSongs().first))
      if (!app.spoken.isSpoken(s.path)) s,
  ];
  List<MediaItem> items(Iterable<Song> list) => [
    for (final s in list.take(_most)) itemOf(s),
  ];
  List<MediaItem> groups(String prefix, List<Group> list) => [
    for (final g in list.take(_most))
      _folder('$prefix${g.key}', g.title, g.subtitle),
  ];
  Future<Iterable<Song>> byRule(String id) async {
    final rule = automaticRules().firstWhere((r) => r.id == id);
    return rule.apply(songs, await app.annotations.facts());
  }

  if (parent == AudioService.browsableRootId) {
    return [
      _folder('fav', tr('Favoris')),
      _folder('playlists', tr('Playlists')),
      _folder('albums', tr('Albums')),
      _folder('artists', tr('Artistes')),
      _folder('auto:recent', tr('Ajoutés récemment')),
      _folder('auto:played', tr('Écoutés récemment')),
      _folder('auto:top', tr('Les plus écoutés')),
    ];
  }
  if (parent == 'fav') {
    return items(songs.where((s) => app.liked.has(s.path)));
  }
  if (parent.startsWith('auto:')) return items(await byRule(parent));
  if (parent == 'playlists') {
    return [
      for (final (list, size) in await app.playlists.watchAll().first)
        if (size > 0) _folder('pl:${list.id}', list.name, count(size)),
    ];
  }
  if (parent.startsWith('pl:')) {
    final id = int.tryParse(parent.substring(3));
    if (id == null) return [];
    final byPath = {for (final s in songs) s.path: s};
    return items([
      for (final path in await app.playlists.watchPaths(id).first)
        ?byPath[path],
    ]);
  }
  if (parent == 'albums') return groups('al:', albums(songs));
  if (parent.startsWith('al:')) {
    final key = parent.substring(3);
    return items([
      for (final g in albums(songs))
        if (g.key == key) ...g.songs,
    ]);
  }
  if (parent == 'artists') {
    return groups('ar:', artists(songs, app.artists.of));
  }
  if (parent.startsWith('ar:')) {
    final key = parent.substring(3);
    return items([
      for (final g in artists(songs, app.artists.of))
        if (g.key == key) ...g.songs,
    ]);
  }
  return [];
}

/// Hooks the tree into the player, so that cars can browse and play.
void connectBrowser(App app, Handler handler) {
  handler.browse = (parent) => browse(app, parent);
  handler.finder = (query, extras) => find(app, query, extras);
}

/// What to play for a spoken request such as "play Daft Punk". Without words
/// ("play some music"), the whole library in random order.
Future<List<MediaItem>> find(
  App app,
  String query,
  Map<String, dynamic>? extras,
) async {
  final songs = [
    for (final s in app.filters.apply(await app.library.watchSongs().first))
      if (!app.spoken.isSpoken(s.path)) s,
  ];
  // The voice assistant also gives the parts of the request it understood.
  String extra(String key) => '${extras?['android.intent.extra.$key'] ?? ''}';
  final words = query.trim().isNotEmpty
      ? query
      : [extra('title'), extra('artist'), extra('album')].join(' ').trim();
  if (words.isEmpty) return items(songs.toList()..shuffle());
  final wanted = fold(words);
  const liked = ['favoris', 'favori', 'favourites', 'favorites', 'favourite'];
  if (liked.any(wanted.contains)) {
    return items(songs.where((s) => app.liked.has(s.path)).toList()..shuffle());
  }
  final found = search(songs, words)
    ..sort((a, b) {
      final album = fold(a.album).compareTo(fold(b.album));
      if (album != 0) return album;
      final disc = a.disc.compareTo(b.disc);
      return disc != 0 ? disc : a.track.compareTo(b.track);
    });
  return items(found);
}

List<MediaItem> items(List<Song> songs) => [
  for (final s in songs.take(_most)) itemOf(s),
];
