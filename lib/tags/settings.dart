// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/database.dart';
import 'logic.dart';

/// Which signs separate artists, in general and for particular credits.
class ArtistSettings extends ChangeNotifier {
  ArtistSettings(this._preferences);

  static const _default = 'artist_separators';
  static const _overrides = 'artist_separator_overrides';
  final SharedPreferences _preferences;

  String get separators =>
      _preferences.getString(_default) ?? defaultSeparators;

  Map<String, String> get overrides => Map<String, String>.from(
    jsonDecode(_preferences.getString(_overrides) ?? '{}') as Map,
  );

  /// Null goes back to the default.
  void override(Iterable<String> credits, String? separators) {
    final map = overrides;
    for (final credit in credits) {
      if (separators == null) {
        map.remove(credit);
      } else {
        map[credit] = separators;
      }
    }
    _preferences.setString(_overrides, jsonEncode(map));
    notifyListeners();
  }

  void general(String separators) {
    _preferences.setString(_default, separators);
    notifyListeners();
  }

  /// From a backup: what was already chosen here is kept.
  void merge(String? separators, Map<String, String> others) {
    if (separators != null && !_preferences.containsKey(_default)) {
      _preferences.setString(_default, separators);
    }
    _preferences.setString(_overrides, jsonEncode({...others, ...overrides}));
    notifyListeners();
  }

  /// Reads the settings once, to split many songs.
  List<String> Function(String artist, String title) splitter() {
    final general = separators, custom = overrides;
    return (artist, title) => artistsOf(artist, title, general, custom);
  }

  List<String> of(Song song) => splitter()(song.artist, song.title);
}
