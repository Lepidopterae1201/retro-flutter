// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import '../i18n.dart';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'grouping.dart';

/// The Android version names a picture after its artist, keeping only plain
/// letters and digits.
String androidName(String artist) =>
    artist.replaceAll(RegExp('[^a-zA-Z0-9]'), '_').toLowerCase();

/// The artist a picture of an Android backup is for, in that form.
String? androidArtist(String entry) => RegExp(
  r'^#-?\d+#(.*)\.jpeg$',
).firstMatch(p.posix.basename(entry))?[1]?.toLowerCase();

/// When pictures may be looked for on the internet.
enum Download {
  never('Jamais'),
  wifi('Wi-Fi'),
  always('Toujours');

  const Download(this._label);

  final String _label;
  String get label => tr(_label);
}

/// Reads an address. Replaced in tests.
typedef Fetch = Future<List<int>> Function(Uri address);

Future<List<int>> _get(Uri address) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final response = await (await client.getUrl(address)).close();
    if (response.statusCode != 200) {
      throw HttpException('${response.statusCode}', uri: address);
    }
    return await consolidateHttpClientResponseBytes(response);
  } finally {
    client.close();
  }
}

Future<bool> _onWifi() async {
  final found = await Connectivity().checkConnectivity();
  return found.contains(ConnectivityResult.wifi) ||
      found.contains(ConnectivityResult.ethernet);
}

/// The picture of the artist of exactly this name in an answer of Deezer.
String? deezerPicture(String json, String artist) {
  final data = (jsonDecode(json) as Map<String, dynamic>)['data'] as List?;
  for (final found in data ?? const []) {
    final url = found['picture_big'] as String? ?? '';
    // A double slash means Deezer has no picture of this artist.
    if (fold(found['name'] as String) == fold(artist) &&
        url.isNotEmpty &&
        !url.contains('/images/artist//')) {
      return url;
    }
  }
  return null;
}

/// Pictures of artists, whatever the capitals of their name: chosen by the
/// user, or downloaded from Deezer when allowed.
class ArtistImages extends ChangeNotifier {
  ArtistImages(
    this.folder,
    this._preferences, {
    this.fetch = _get,
    this.onWifi = _onWifi,
  });

  static const _key = 'auto_download_images_policy';

  final Directory folder;
  final SharedPreferences _preferences;
  final Fetch fetch;
  final Future<bool> Function() onWifi;

  Download get download =>
      Download.values.asNameMap()[_preferences.getString(_key)] ??
      Download.never;

  void allow(Download choice) {
    _preferences.setString(_key, choice.name);
    _asked.clear();
    notifyListeners();
  }

  /// Chosen (no suffix), downloaded (`.web`) or refused (`.none`).
  File _file(String artist, [String suffix = '']) {
    final name = base64Url.encode(utf8.encode(artist.toLowerCase()));
    // File names cannot be longer than 255.
    final short = name.length > 200 ? name.substring(0, 200) : name;
    return File(p.join(folder.path, '$short$suffix'));
  }

  File? chosen(String artist) {
    final file = _file(artist);
    return file.existsSync() ? file : null;
  }

  File? of(String artist) {
    final web = _file(artist, '.web');
    return chosen(artist) ?? (web.existsSync() ? web : null);
  }

  Future<void> _write(File file, List<int> bytes) async {
    await folder.create(recursive: true);
    await file.writeAsBytes(bytes);
    // The previous picture had the same address.
    await FileImage(file).evict();
  }

  Future<void> _delete(File file) async {
    if (!file.existsSync()) return;
    await file.delete();
    await FileImage(file).evict();
  }

  Future<void> set(String artist, List<int> bytes) async {
    await _delete(_file(artist, '.none'));
    await _write(_file(artist), bytes);
    notifyListeners();
  }

  /// A removed picture is not downloaded again.
  Future<void> remove(String artist) async {
    await _delete(_file(artist));
    await _delete(_file(artist, '.web'));
    await _write(_file(artist, '.none'), const []);
    notifyListeners();
  }

  /// Asked once each time the application runs.
  final _asked = <String>{};
  Future<void> _queue = Future.value();

  /// Looks for a missing picture, one artist after the other.
  Future<void> want(String artist) {
    if (download == Download.never ||
        artist == unknownArtist ||
        of(artist) != null ||
        _file(artist, '.none').existsSync() ||
        !_asked.add(artist.toLowerCase())) {
      return _queue;
    }
    return _queue = _queue.then((_) => _download(artist));
  }

  Future<void> _download(String artist) async {
    try {
      // The choice or the network may have changed while waiting.
      if (download == Download.never ||
          download == Download.wifi && !await onWifi()) {
        _asked.remove(artist.toLowerCase());
        return;
      }
      final answer = await fetch(
        Uri.https('api.deezer.com', '/search/artist', {
          'q': artist,
          'limit': '5',
        }),
      );
      final address = deezerPicture(utf8.decode(answer), artist);
      if (address == null) return;
      final bytes = await fetch(Uri.parse(address));
      if (_file(artist, '.none').existsSync()) return;
      await _write(_file(artist, '.web'), bytes);
      notifyListeners();
    } catch (_) {
      // No network or an odd answer: tried again next time.
    }
  }
}
