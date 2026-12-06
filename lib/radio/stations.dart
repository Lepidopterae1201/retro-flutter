// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

/// Live stations: the community directory radio-browser.info and favourites.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../online/web.dart';

class Station {
  const Station({
    required this.id,
    required this.name,
    required this.url,
    this.tags = '',
    this.country = '',
    this.state = '',
    this.codec = '',
    this.bitrate = 0,
  });

  final String id, name, url, tags, country, state, codec;
  final int bitrate;

  /// Where it is, what it plays and how well.
  String get details {
    String join(Iterable<String> parts, String with_) =>
        parts.where((s) => s.trim().isNotEmpty).join(with_);
    return join([
      join([state, country], ', '),
      join(tags.split(',').take(3), ', '),
      join([
        if (codec != 'UNKNOWN') codec,
        if (bitrate > 0) '$bitrate kb/s',
      ], ' '),
    ], ' · ');
  }

  Map<String, Object> toJson() => {
    'stationuuid': id,
    'name': name,
    'url_resolved': url,
    'tags': tags,
    'country': country,
    'state': state,
    'codec': codec,
    'bitrate': bitrate,
  };

  /// The directory's answer, also the shape of saved favourites (those of the
  /// Android application included).
  static List<Station> list(String json) {
    final found = <Station>[];
    for (final s in (jsonDecode(json) as List).cast<Map<String, dynamic>>()) {
      String text(String key) => (s[key] ?? '').toString().trim();
      final url = text('url_resolved').isEmpty
          ? text('url')
          : text('url_resolved');
      if (url.isEmpty || text('name').isEmpty) continue;
      found.add(
        Station(
          id: text('stationuuid').isEmpty ? url : text('stationuuid'),
          name: text('name'),
          url: url,
          tags: text('tags'),
          country: text('country'),
          state: text('state'),
          codec: text('codec'),
          bitrate: int.tryParse(text('bitrate')) ?? 0,
        ),
      );
    }
    return found;
  }
}

class Favourites extends ChangeNotifier {
  Favourites(this._preferences) {
    try {
      all = Station.list(_preferences.getString(_key) ?? '[]');
    } on FormatException {
      all = [];
    }
  }

  static const _key = 'radio_favourites';
  final SharedPreferences _preferences;
  late List<Station> all;

  bool has(Station station) => all.any((s) => s.id == station.id);

  void _save(List<Station> stations) {
    all = stations
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _preferences.setString(_key, jsonEncode(all));
    notifyListeners();
  }

  void toggle(Station station) => _save(
    has(station)
        ? all.where((s) => s.id != station.id).toList()
        : [...all, station],
  );

  /// Adds those not already there and tells how many.
  int merge(List<Station> others) {
    final added = [
      for (final s in {for (final s in others) s.id: s}.values)
        if (!has(s)) s,
    ];
    if (added.isNotEmpty) _save([...all, ...added]);
    return added.length;
  }
}

/// Most listened first.
Future<List<Station>> searchStations(
  String name,
  String genre,
  String countryCode,
) async {
  Object failure = Exception();
  for (final server in ['de1', 'de2', 'fi1']) {
    final url =
        Uri.https('$server.api.radio-browser.info', '/json/stations/search', {
          'name': name.trim(),
          'tag': genre.trim().toLowerCase(),
          'countrycode': countryCode,
          'hidebroken': 'true',
          'order': 'clickcount',
          'reverse': 'true',
          'limit': '60',
        });
    try {
      return Station.list(await downloadText(url));
    } catch (e) {
      failure = e;
    }
  }
  throw failure;
}
