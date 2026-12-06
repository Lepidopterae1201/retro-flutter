// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import '../data/database.dart';

DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

/// Days in a row with at least one listen: the one running at [now] (still
/// alive if today has none yet but yesterday had), and the longest ever.
({int current, int best}) streaks(Iterable<DateTime> listens, DateTime now) {
  final days = {for (final t in listens) _day(t)}.toList()..sort();
  if (days.isEmpty) return (current: 0, best: 0);
  var best = 1, run = 1;
  for (var i = 1; i < days.length; i++) {
    run =
        _day(
          days[i - 1].add(const Duration(days: 1, hours: 12)),
        ).isAtSameMomentAs(days[i])
        ? run + 1
        : 1;
    if (run > best) best = run;
  }
  final today = _day(now);
  final last = days.last;
  final gap = today.difference(last).inDays;
  // A run is still going if it reached today or yesterday.
  final current = gap <= 1 ? run : 0;
  return (current: current, best: best);
}

/// Listens in each hour of the day.
List<int> byHour(Iterable<DateTime> listens) {
  final hours = List.filled(24, 0);
  for (final t in listens) {
    hours[t.hour]++;
  }
  return hours;
}

/// What was heard on this day of the year, in earlier years, newest first.
List<Listen> onThisDay(Iterable<Listen> all, DateTime now) {
  final found = [
    for (final l in all)
      if (_same(DateTime.fromMillisecondsSinceEpoch(l.playedAt), now)) l,
  ]..sort((a, b) => b.playedAt.compareTo(a.playedAt));
  return found;
}

bool _same(DateTime t, DateTime now) =>
    t.year < now.year && t.month == now.month && t.day == now.day;

/// How much more (or less) than [before], in percent; null without a basis.
int? change(int now, int before) =>
    before <= 0 ? null : ((now - before) * 100 / before).round();
