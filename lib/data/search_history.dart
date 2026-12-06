// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'package:shared_preferences/shared_preferences.dart';

const _size = 10;

/// [history] with [query] in front, without duplicates.
List<String> remember(List<String> history, String query) {
  final added = query.trim();
  if (added.length < 2) return history;
  return [
    added,
    ...history.where((past) => past.toLowerCase() != added.toLowerCase()),
  ].take(_size).toList();
}

/// Recent searches, newest first.
class SearchHistory {
  SearchHistory(this._preferences);

  static const _key = 'search_history';
  final SharedPreferences _preferences;

  List<String> get all => _preferences.getStringList(_key) ?? [];

  void add(String query) =>
      _preferences.setStringList(_key, remember(all, query));

  void remove(String query) => _preferences.setStringList(
    _key,
    all.where((past) => past != query).toList(),
  );

  void clear() => _preferences.remove(_key);
}
