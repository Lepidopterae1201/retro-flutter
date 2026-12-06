// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'database.dart';

/// What the user does not want to see in the library. Files are not touched.
class Filters extends ChangeNotifier {
  Filters(this._preferences)
    : excluded = {...?_preferences.getStringList('excluded_folders')},
      allowed = {...?_preferences.getStringList('allowed_folders')},
      hidden = {...?_preferences.getStringList('hidden_songs')},
      minimumSeconds = _preferences.getInt('minimum_seconds') ?? 0;

  final SharedPreferences _preferences;

  /// Blacklist: nothing under these folders is shown.
  final Set<String> excluded;

  /// Whitelist: when not empty, only what is under these folders is shown.
  final Set<String> allowed;

  /// Songs hidden one by one.
  final Set<String> hidden;

  /// Shorter songs are left out; 0 keeps everything.
  int minimumSeconds;

  static bool _under(String path, Set<String> folders) =>
      folders.any((folder) => p.isWithin(folder, path));

  /// A song of unknown duration is kept: better shown than lost.
  bool keeps(Song song) =>
      !hidden.contains(song.path) &&
      !_under(song.path, excluded) &&
      (allowed.isEmpty || _under(song.path, allowed)) &&
      (song.durationMs <= 0 || song.durationMs >= minimumSeconds * 1000);

  List<Song> apply(List<Song> songs) => songs.where(keeps).toList();

  void _changed() {
    _preferences.setStringList('excluded_folders', excluded.toList());
    _preferences.setStringList('allowed_folders', allowed.toList());
    _preferences.setStringList('hidden_songs', hidden.toList());
    _preferences.setInt('minimum_seconds', minimumSeconds);
    notifyListeners();
  }

  /// A folder is in one list at most.
  void exclude(String folder) {
    allowed.remove(folder);
    excluded.add(folder);
    _changed();
  }

  void allow(String folder) {
    excluded.remove(folder);
    allowed.add(folder);
    _changed();
  }

  void forget(String folder) {
    excluded.remove(folder);
    allowed.remove(folder);
    _changed();
  }

  void hide(String path) {
    hidden.add(path);
    _changed();
  }

  void show(String path) {
    hidden.remove(path);
    _changed();
  }

  void minimum(int seconds) {
    minimumSeconds = seconds;
    _changed();
  }
}
