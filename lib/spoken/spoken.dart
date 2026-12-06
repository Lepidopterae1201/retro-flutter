// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

/// Audiobooks and podcasts: marked folders and files, where each was left, and
/// their own speed.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// Closer than this to either end, there is nothing worth resuming.
const _edge = Duration(seconds: 5);

/// The position to keep, or null to start over next time.
Duration? toKeep(Duration position, Duration? duration) =>
    position < _edge ||
        (duration != null &&
            duration > Duration.zero &&
            position >= duration - _edge)
    ? null
    : position;

/// Folders that Android itself reserves for this.
final _reserved = RegExp(r'/(audiobooks|podcasts)/', caseSensitive: false);

class Spoken extends ChangeNotifier {
  Spoken(this._preferences, this._home)
    : folders = {...?_preferences.getStringList('spoken_folders')},
      files = {...?_preferences.getStringList('spoken_files')},
      excluded = {...?_preferences.getStringList('spoken_excluded')},
      speed = _preferences.getDouble('spoken_speed') ?? 1,
      musicSpeed = _preferences.getDouble('music_speed') ?? 1,
      _positions = Map<String, int>.from(
        jsonDecode(_preferences.getString('spoken_positions') ?? '{}') as Map,
      );

  final SharedPreferences _preferences;

  /// The folder of the application: paths under it are saved relative.
  final String _home;

  final Set<String> folders, files, excluded;
  double speed, musicSpeed;
  final Map<String, int> _positions;

  String _key(String path) =>
      p.isWithin(_home, path) ? p.relative(path, from: _home) : path;

  String _path(String key) => p.join(_home, key);

  bool isSpoken(String path) {
    final key = _key(path);
    if (excluded.contains(key)) return false;
    return files.contains(key) ||
        folders.any((f) => p.isWithin(_path(f), path)) ||
        _reserved.hasMatch(path);
  }

  bool isFolder(String folder) => folders.contains(_key(folder));

  void _save() {
    _preferences.setStringList('spoken_folders', folders.toList());
    _preferences.setStringList('spoken_files', files.toList());
    _preferences.setStringList('spoken_excluded', excluded.toList());
    _preferences.setDouble('spoken_speed', speed);
    _preferences.setDouble('music_speed', musicSpeed);
    notifyListeners();
  }

  void toggleFolder(String folder) {
    final key = _key(folder);
    if (!folders.remove(key)) folders.add(key);
    _save();
  }

  /// In, unless they all already are.
  bool toggle(Iterable<String> paths) {
    final spoken = !paths.every(isSpoken);
    for (final path in paths) {
      final key = _key(path);
      (spoken ? excluded : files).remove(key);
      (spoken ? files : excluded).add(key);
    }
    _save();
    return spoken;
  }

  double speedOf(String path) => isSpoken(path) ? speed : musicSpeed;

  void setSpeed(String path, double value) {
    isSpoken(path) ? speed = value : musicSpeed = value;
    _save();
  }

  Duration position(String path) =>
      Duration(milliseconds: _positions[_key(path)] ?? 0);

  void _savePositions() =>
      _preferences.setString('spoken_positions', jsonEncode(_positions));

  /// Only spoken files are remembered.
  void keep(String path, Duration position, Duration? duration) {
    if (!isSpoken(path)) return;
    final kept = toKeep(position, duration)?.inMilliseconds;
    final key = _key(path);
    if (_positions[key] == kept) return;
    kept == null ? _positions.remove(key) : _positions[key] = kept;
    _savePositions();
  }

  void forget(String path) {
    if (_positions.remove(_key(path)) != null) _savePositions();
  }

  /// Everything, in the shape a backup is read.
  String export() => jsonEncode({
    'folders': [for (final f in folders) _path(f)],
    'files': [for (final f in files) _path(f)],
    'excluded': [for (final f in excluded) _path(f)],
    'speed': speed,
    'musicSpeed': musicSpeed,
    'positions': {for (final e in _positions.entries) _path(e.key): e.value},
  });

  /// Adds what a backup of the Android application holds; what is here wins.
  /// [local] finds the file here. Tells how many positions were added.
  int restore(String json, String Function(String) local) {
    final data = jsonDecode(json) as Map<String, dynamic>;
    List<String> list(String name) => ((data[name] ?? []) as List).cast();
    folders.addAll(list('folders').map(_key));
    for (final path in list('files').map(local).map(_key)) {
      if (!excluded.contains(path)) files.add(path);
    }
    for (final path in list('excluded').map(local).map(_key)) {
      if (!files.contains(path)) excluded.add(path);
    }
    if (speed == 1) speed = ((data['speed'] ?? 1) as num).toDouble();
    if (musicSpeed == 1) {
      musicSpeed = ((data['musicSpeed'] ?? 1) as num).toDouble();
    }
    var added = 0;
    final positions = (data['positions'] ?? {}) as Map<String, dynamic>;
    for (final MapEntry(:key, :value) in positions.entries) {
      final here = _key(local(key));
      if (_positions.containsKey(here)) continue;
      _positions[here] = (value as num).toInt();
      added++;
    }
    _savePositions();
    _save();
    return added;
  }
}
