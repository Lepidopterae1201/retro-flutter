// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import '../i18n.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'database.dart';
import 'grouping.dart';

/// One way to order a page, with the direction it starts in.
class SortKey {
  const SortKey(this.name, this._label, {this.ascending = true});

  final String name;
  final String _label;
  final bool ascending;
  String get label => tr(_label);
}

const songKeys = [
  SortKey('title', 'Titre'),
  SortKey('artist', 'Artiste'),
  SortKey('album', 'Album'),
  SortKey('added', 'Date d’ajout', ascending: false),
  SortKey('year', 'Année', ascending: false),
  SortKey('duration', 'Durée'),
];

const albumKeys = [
  SortKey('name', 'Nom'),
  SortKey('artist', 'Artiste'),
  SortKey('year', 'Année', ascending: false),
  SortKey('added', 'Date d’ajout', ascending: false),
  SortKey('count', 'Nombre de titres', ascending: false),
];

const artistKeys = [
  SortKey('name', 'Nom'),
  SortKey('added', 'Date d’ajout', ascending: false),
  SortKey('count', 'Nombre de titres', ascending: false),
];

const folderKeys = artistKeys;

const playlistKeys = [
  SortKey('name', 'Nom'),
  SortKey('count', 'Nombre de titres', ascending: false),
];

/// The order chosen for each page, kept between launches.
class Sorting extends ChangeNotifier {
  Sorting(this._preferences);

  final SharedPreferences _preferences;

  /// The key and direction of [page]; [keys] come first-to-default.
  (SortKey, bool) of(String page, List<SortKey> keys) {
    final saved = _preferences.getString('sort_$page')?.split(':');
    final key = keys.firstWhere(
      (k) => k.name == saved?.first,
      orElse: () => keys.first,
    );
    if (saved == null || saved.first != key.name) return (key, key.ascending);
    return (key, saved.last == 'up');
  }

  /// Choosing the key already in use reverses it.
  void choose(String page, List<SortKey> keys, SortKey key) {
    final (current, up) = of(page, keys);
    final ascending = current == key ? !up : key.ascending;
    _preferences.setString(
      'sort_$page',
      '${key.name}:${ascending ? 'up' : 'down'}',
    );
    notifyListeners();
  }
}

int _text(String a, String b) => fold(a).compareTo(fold(b));

/// The direction applies to [by] only: ties always read from A to Z.
List<T> _sorted<T>(
  List<T> items,
  Comparator<T> by,
  Comparator<T> tie,
  bool ascending,
) => [...items]
  ..sort((a, b) {
    final order = ascending ? by(a, b) : by(b, a);
    return order != 0 ? order : tie(a, b);
  });

List<Song> sortSongs(List<Song> songs, SortKey key, bool ascending) {
  final Comparator<Song> by = switch (key.name) {
    'artist' => (a, b) => _text(a.artist, b.artist),
    'album' => (a, b) {
      final name = _text(a.album, b.album);
      return name != 0 ? name : a.track.compareTo(b.track);
    },
    'added' => (a, b) => a.added.compareTo(b.added),
    'year' => (a, b) => a.year.compareTo(b.year),
    'duration' => (a, b) => a.durationMs.compareTo(b.durationMs),
    _ => (a, b) => _text(a.title, b.title),
  };
  return _sorted(songs, by, (a, b) => _text(a.title, b.title), ascending);
}

List<Group> sortGroups(List<Group> groups, SortKey key, bool ascending) {
  int latest(Group g) => g.songs.fold(
    0,
    (m, s) =>
        s.added.millisecondsSinceEpoch > m ? s.added.millisecondsSinceEpoch : m,
  );
  int year(Group g) => g.songs.fold(0, (m, s) => s.year > m ? s.year : m);
  final Comparator<Group> by = switch (key.name) {
    'artist' => (a, b) => _text(a.subtitle, b.subtitle),
    'year' => (a, b) => year(a).compareTo(year(b)),
    'added' => (a, b) => latest(a).compareTo(latest(b)),
    'count' => (a, b) => a.songs.length.compareTo(b.songs.length),
    _ => (a, b) => _text(a.title, b.title),
  };
  return _sorted(groups, by, (a, b) => _text(a.title, b.title), ascending);
}

List<(Playlist, int)> sortPlaylists(
  List<(Playlist, int)> lists,
  SortKey key,
  bool ascending,
) => _sorted(
  lists,
  (a, b) =>
      key.name == 'count' ? a.$2.compareTo(b.$2) : _text(a.$1.name, b.$1.name),
  (a, b) => _text(a.$1.name, b.$1.name),
  ascending,
);
