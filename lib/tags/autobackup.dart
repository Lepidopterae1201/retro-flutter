// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../ui/common.dart';
import 'export.dart';

/// Everything but the music, as the bytes of a backup file.
Future<List<int>> backupOf(App app) async => exportBackup(
  annotations: app.annotations,
  playlists: app.playlists,
  images: app.images,
  lyrics: app.lyrics,
  favourites: app.favourites,
  spoken: app.spoken,
  preferences: await SharedPreferences.getInstance(),
);

/// The name of a backup made on [day], such as `phalene-music-2026-12-06.rmbak`.
String backupName(DateTime day) =>
    'phalene-music-${day.toIso8601String().substring(0, 10)}.rmbak';

/// Which of [names] to remove so that only the [keep] newest remain. Names
/// carry their date, so alphabetical order is chronological.
List<String> toPrune(Iterable<String> names, {int keep = 5}) {
  final backups = [
    for (final n in names)
      if (RegExp(r'^phalene-music-\d{4}-\d{2}-\d{2}\.rmbak$').hasMatch(n)) n,
  ]..sort();
  return backups.length <= keep
      ? []
      : backups.sublist(0, backups.length - keep);
}

/// A backup made by itself every week, when the application is opened.
class AutoBackup extends ChangeNotifier {
  AutoBackup(this._preferences);

  static const _enabled = 'auto_backup', _folder = 'auto_backup_folder';
  static const _last = 'auto_backup_last';
  static const every = Duration(days: 7);
  final SharedPreferences _preferences;

  bool get enabled => _preferences.getBool(_enabled) ?? false;

  /// Null for the default place.
  String? get folder => _preferences.getString(_folder);

  DateTime? get last {
    final millis = _preferences.getInt(_last);
    return millis == null ? null : DateTime.fromMillisecondsSinceEpoch(millis);
  }

  /// The last error, until the next success.
  String? error;
  bool running = false;

  Future<void> setEnabled(bool on) async {
    await _preferences.setBool(_enabled, on);
    notifyListeners();
  }

  Future<void> setFolder(String? path) async {
    path == null
        ? await _preferences.remove(_folder)
        : await _preferences.setString(_folder, path);
    notifyListeners();
  }

  bool due(DateTime now) {
    final at = last;
    return enabled && (at == null || now.difference(at) >= every);
  }

  /// Where a backup goes: the chosen folder, else Documents on Android (any
  /// sync tool can watch it), else the application's folder, which iOS shows in
  /// the Files application.
  String place(App app) =>
      folder ??
      (Platform.isAndroid
          ? '/storage/emulated/0/Documents/Phalene'
          : p.join(app.documents, 'backups'));

  /// Makes a backup now. Returns the file written; null if it failed, with
  /// [error] saying why.
  Future<String?> run(App app, {DateTime? now}) async {
    if (running) return null;
    running = true;
    notifyListeners();
    try {
      final folder = Directory(place(app));
      await folder.create(recursive: true);
      final day = now ?? DateTime.now();
      final file = File(p.join(folder.path, backupName(day)));
      await file.writeAsBytes(await backupOf(app), flush: true);
      for (final old in toPrune([
        for (final f in folder.listSync().whereType<File>()) p.basename(f.path),
      ])) {
        await File(p.join(folder.path, old)).delete();
      }
      await _preferences.setInt(_last, day.millisecondsSinceEpoch);
      error = null;
      return file.path;
    } catch (e) {
      error = '$e';
      return null;
    } finally {
      running = false;
      notifyListeners();
    }
  }

  /// When the application opens: a week has passed, so it is time.
  Future<void> runIfDue(App app) async {
    if (due(DateTime.now())) await run(app);
  }
}
