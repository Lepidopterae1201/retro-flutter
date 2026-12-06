// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'dart:convert';
import 'dart:math' show Random;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../i18n.dart';
import '../tags/logic.dart';
import 'database.dart';
import 'grouping.dart' show fold;

/// What is known about the songs, to apply a rule.
class Facts {
  Facts({
    required this.plays,
    required this.tags,
    this.lastPlayed = const {},
    DateTime? now,
  }) : now = now ?? DateTime.now();

  /// When each file was last heard, in milliseconds.
  final Map<String, int> lastPlayed;

  /// Listens of each file.
  final Map<String, int> plays;

  /// Tags of each file, as [normalize] writes them.
  final Map<String, Set<String>> tags;
  final DateTime now;
}

enum SmartOrder { title, added, plays, lastPlayed, random }

/// A playlist that fills itself: the songs matching all of its conditions.
class SmartRule {
  const SmartRule({
    required this.id,
    required this.name,
    this.tags = const [],
    this.artist = '',
    this.genre = '',
    this.yearFrom,
    this.yearTo,
    this.minPlays,
    this.maxPlays,
    this.addedDays,
    this.order = SmartOrder.title,
    this.limit,
  });

  /// Ready-made ones have fixed identifiers, starting with `auto:`.
  final String id;
  final String name;

  /// Every one of these tags is wanted.
  final List<String> tags;

  /// Part of the artist or genre, without capitals or accents.
  final String artist, genre;
  final int? yearFrom, yearTo;

  /// Number of listens, at least and at most.
  final int? minPlays, maxPlays;

  /// Added during the last days.
  final int? addedDays;
  final SmartOrder order;
  final int? limit;

  bool get automatic => id.startsWith('auto:');

  bool matches(Song song, Facts facts) {
    final plays = facts.plays[song.path] ?? 0;
    if (artist.isNotEmpty && !fold(song.artist).contains(fold(artist))) {
      return false;
    }
    if (genre.isNotEmpty && !fold(song.genre).contains(fold(genre))) {
      return false;
    }
    if ((yearFrom != null || yearTo != null) && song.year == 0) return false;
    if (yearFrom != null && song.year < yearFrom!) return false;
    if (yearTo != null && song.year > yearTo!) return false;
    if (minPlays != null && plays < minPlays!) return false;
    if (maxPlays != null && plays > maxPlays!) return false;
    if (addedDays != null &&
        song.added.isBefore(facts.now.subtract(Duration(days: addedDays!)))) {
      return false;
    }
    final own = facts.tags[song.path] ?? const <String>{};
    return tags.every((t) => own.contains(normalize(t)));
  }

  List<Song> apply(Iterable<Song> songs, Facts facts, [Random? random]) {
    final found = songs.where((s) => matches(s, facts)).toList();
    int title(Song a, Song b) => fold(a.title).compareTo(fold(b.title));
    switch (order) {
      case SmartOrder.title:
        found.sort(title);
      case SmartOrder.added:
        found.sort((a, b) {
          final by = b.added.compareTo(a.added);
          return by != 0 ? by : title(a, b);
        });
      case SmartOrder.plays:
        found.sort((a, b) {
          final by = (facts.plays[b.path] ?? 0).compareTo(
            facts.plays[a.path] ?? 0,
          );
          return by != 0 ? by : title(a, b);
        });
      case SmartOrder.lastPlayed:
        found.sort((a, b) {
          final by = (facts.lastPlayed[b.path] ?? 0).compareTo(
            facts.lastPlayed[a.path] ?? 0,
          );
          return by != 0 ? by : title(a, b);
        });
      case SmartOrder.random:
        found.shuffle(random);
    }
    return limit == null ? found : found.take(limit!).toList();
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'tags': tags,
    'artist': artist,
    'genre': genre,
    'yearFrom': yearFrom,
    'yearTo': yearTo,
    'minPlays': minPlays,
    'maxPlays': maxPlays,
    'addedDays': addedDays,
    'order': order.name,
    'limit': limit,
  };

  static SmartRule fromJson(Map<String, dynamic> j) => SmartRule(
    id: j['id'] as String,
    name: j['name'] as String,
    tags: [...?(j['tags'] as List?)?.cast<String>()],
    artist: j['artist'] as String? ?? '',
    genre: j['genre'] as String? ?? '',
    yearFrom: j['yearFrom'] as int?,
    yearTo: j['yearTo'] as int?,
    minPlays: j['minPlays'] as int?,
    maxPlays: j['maxPlays'] as int?,
    addedDays: j['addedDays'] as int?,
    order: SmartOrder.values.firstWhere(
      (o) => o.name == j['order'],
      orElse: () => SmartOrder.title,
    ),
    limit: j['limit'] as int?,
  );
}

/// The rules made by the user.
class SmartStore extends ChangeNotifier {
  SmartStore(this._preferences);

  static const _key = 'smart_lists';
  final SharedPreferences _preferences;

  List<SmartRule> get all {
    try {
      return [
        for (final j
            in jsonDecode(_preferences.getString(_key) ?? '[]') as List)
          SmartRule.fromJson(j as Map<String, dynamic>),
      ];
    } catch (_) {
      return [];
    }
  }

  /// Replaces the rule of the same identifier, or adds it.
  void save(SmartRule rule) {
    final rules = all;
    final at = rules.indexWhere((r) => r.id == rule.id);
    at < 0 ? rules.add(rule) : rules[at] = rule;
    _write(rules);
  }

  void remove(String id) => _write(all.where((r) => r.id != id).toList());

  String newId() => 'smart:${DateTime.now().microsecondsSinceEpoch}';

  void _write(List<SmartRule> rules) {
    _preferences.setString(
      _key,
      jsonEncode([for (final r in rules) r.toJson()]),
    );
    notifyListeners();
  }
}

/// The ready-made ones, drawn from what was listened to.
List<SmartRule> automaticRules() => [
  SmartRule(
    id: 'auto:recent',
    name: tr('Ajoutés récemment'),
    addedDays: 30,
    order: SmartOrder.added,
    limit: 100,
  ),
  SmartRule(
    id: 'auto:played',
    name: tr('Écoutés récemment'),
    minPlays: 1,
    order: SmartOrder.lastPlayed,
    limit: 100,
  ),
  SmartRule(
    id: 'auto:top',
    name: tr('Les plus écoutés'),
    minPlays: 1,
    order: SmartOrder.plays,
    limit: 50,
  ),
  SmartRule(id: 'auto:never', name: tr('Jamais écoutés'), maxPlays: 0),
];
