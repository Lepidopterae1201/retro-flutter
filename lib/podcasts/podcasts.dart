// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../online/web.dart';
import 'feed.dart';

/// A podcast the user follows.
class Subscription {
  Subscription(
    this.url,
    this.title, {
    this.image,
    this.auto = 0,
    Set<String>? seen,
  }) : seen = seen ?? {};

  final String url, title;
  final String? image;

  /// How many of the latest episodes are downloaded by themselves; 0 for none.
  int auto;

  /// Episodes already offered or fetched, so that a deleted one stays deleted.
  final Set<String> seen;

  Map<String, Object?> toJson() => {
    'url': url,
    'title': title,
    'image': image,
    'auto': auto,
    'seen': seen.toList(),
  };

  static Subscription fromJson(Map<String, dynamic> j) => Subscription(
    j['url'] as String,
    j['title'] as String,
    image: j['image'] as String?,
    auto: j['auto'] as int? ?? 0,
    seen: {...?(j['seen'] as List?)?.cast<String>()},
  );
}

/// A podcast found by searching.
class Hit {
  const Hit(this.title, this.artist, this.feed, this.image);

  final String title, artist, feed;
  final String? image;
}

List<Hit> parseHits(String json) => [
  for (final r in (jsonDecode(json)['results'] as List).cast<Map>())
    if (r['feedUrl'] is String)
      Hit(
        '${r['collectionName'] ?? r['trackName'] ?? r['feedUrl']}',
        '${r['artistName'] ?? ''}',
        r['feedUrl'] as String,
        r['artworkUrl100'] as String?,
      ),
];

/// Subscriptions and downloads. Episodes are saved in `podcasts/<name>/` of the
/// application: that folder is treated as spoken audio, so each one is resumed
/// where it was left.
class Podcasts extends ChangeNotifier {
  Podcasts(this._preferences, String home)
    : folder = Directory(p.join(home, 'podcasts'));

  static const _key = 'podcasts', _checked = 'podcasts_checked';
  static const _wifi = 'podcasts_wifi_only';
  final SharedPreferences _preferences;
  final Directory folder;

  /// Download of each episode in progress, by its identifier.
  final progress = <String, ValueNotifier<double?>>{};

  List<Subscription> get all {
    try {
      return [
        for (final j
            in jsonDecode(_preferences.getString(_key) ?? '[]') as List)
          Subscription.fromJson(j as Map<String, dynamic>),
      ];
    } catch (_) {
      return [];
    }
  }

  void _write(List<Subscription> list) {
    _preferences.setString(
      _key,
      jsonEncode([for (final s in list) s.toJson()]),
    );
    notifyListeners();
  }

  bool get wifiOnly => _preferences.getBool(_wifi) ?? true;

  void setWifiOnly(bool on) {
    _preferences.setBool(_wifi, on);
    notifyListeners();
  }

  Subscription? of(String url) {
    for (final s in all) {
      if (s.url == url) return s;
    }
    return null;
  }

  void subscribe(Feed feed) {
    if (of(feed.url) != null) return;
    // What is already published is not fetched by itself: only what comes next.
    _write([
      ...all,
      Subscription(
        feed.url,
        feed.title,
        image: feed.image,
        seen: {for (final e in feed.episodes) e.guid},
      ),
    ]);
  }

  void unsubscribe(String url) =>
      _write(all.where((s) => s.url != url).toList());

  /// [count] of the latest episodes are fetched by themselves from now on.
  void setAuto(Feed feed, int count) {
    final list = all;
    final at = list.indexWhere((s) => s.url == feed.url);
    if (at < 0) return;
    list[at].auto = count;
    // Turning it on fetches the latest ones, so they are not "seen" yet.
    if (count > 0) {
      list[at].seen.removeAll([
        for (final e in feed.episodes.take(count)) e.guid,
      ]);
    }
    _write(list);
  }

  Future<Feed> fetch(String url) async => parseFeed(
    await downloadText(Uri.parse(url), agent: 'PhaleneMusic/1.1'),
    url,
  );

  Future<List<Hit>> search(String term) async => parseHits(
    await downloadText(
      Uri.https('itunes.apple.com', '/search', {
        'media': 'podcast',
        'limit': '15',
        'term': term,
      }),
      agent: 'PhaleneMusic/1.1',
    ),
  );

  Directory folderOf(String podcast) =>
      Directory(p.join(folder.path, safeName(podcast)));

  File fileOf(String podcast, Episode e) =>
      File(p.join(folderOf(podcast).path, fileNameOf(e)));

  bool has(String podcast, Episode e) => fileOf(podcast, e).existsSync();

  /// Fetches an episode. Throws when it fails.
  Future<File> download(String podcast, Episode e) async {
    final target = fileOf(podcast, e);
    if (target.existsSync()) return target;
    final bar = progress.putIfAbsent(e.guid, () => ValueNotifier(0));
    bar.value = 0;
    notifyListeners();
    try {
      await downloadTo(
        Uri.parse(e.url),
        target,
        onProgress: (done) => bar.value = done,
      );
      return target;
    } finally {
      progress.remove(e.guid);
      notifyListeners();
    }
  }

  void delete(String podcast, Episode e) {
    final file = fileOf(podcast, e);
    if (file.existsSync()) file.deleteSync();
    notifyListeners();
  }

  /// Marks episodes as seen, without fetching them.
  void markSeen(String url, Iterable<String> guids) {
    final list = all;
    final at = list.indexWhere((s) => s.url == url);
    if (at < 0) return;
    list[at].seen.addAll(guids);
    _write(list);
  }

  Future<bool> _allowed() async {
    if (!wifiOnly) return true;
    final links = await Connectivity().checkConnectivity();
    return links.contains(ConnectivityResult.wifi) ||
        links.contains(ConnectivityResult.ethernet);
  }

  bool running = false;

  /// Looks for new episodes of the podcasts set to download by themselves, and
  /// fetches them. Returns how many came. Nothing happens more than every six
  /// hours unless [force], nor over mobile data if so chosen.
  Future<int> refresh({bool force = false}) async {
    if (running) return 0;
    final last = _preferences.getInt(_checked) ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!force && now - last < const Duration(hours: 6).inMilliseconds) {
      return 0;
    }
    final wanted = all.where((s) => s.auto > 0).toList();
    if (wanted.isEmpty || !await _allowed()) return 0;
    running = true;
    var came = 0;
    try {
      for (final s in wanted) {
        try {
          final feed = await fetch(s.url);
          final fresh = toFetch(
            feed.episodes,
            s.auto,
            seen: of(s.url)?.seen ?? s.seen,
            have: (e) => has(s.title, e),
          );
          for (final e in fresh) {
            await download(s.title, e);
            came++;
          }
          markSeen(s.url, feed.episodes.take(s.auto).map((e) => e.guid));
        } catch (_) {
          // A feed that fails is tried again next time.
        }
      }
      await _preferences.setInt(_checked, now);
    } finally {
      running = false;
    }
    return came;
  }
}
