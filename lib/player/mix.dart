// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

/// The volumes of the two songs of a crossfade, [done] being how far it went
/// (0 to 1). Equal power keeps the loudness steady through the middle.
(double leaving, double arriving) mixVolumes(double done) {
  final at = done.clamp(0.0, 1.0);
  return (_cosine(at), _cosine(1 - at));
}

double _cosine(double x) {
  // cos(x·π/2) without importing dart:math for one call.
  var term = 1.0, sum = 1.0;
  final y = x * 1.5707963267948966;
  for (var i = 1; i < 8; i++) {
    term *= -y * y / ((2 * i - 1) * (2 * i));
    sum += term;
  }
  return sum < 0 ? 0 : sum;
}

/// Whether a crossfade of [seconds] should start now: the song is long enough
/// for it, close enough to its end, and not just about to finish anyway.
bool shouldMix({
  required int seconds,
  required Duration? duration,
  required Duration position,
  required bool hasNext,
}) {
  if (seconds <= 0 || duration == null || !hasNext) return false;
  final left = duration - position;
  if (duration < Duration(seconds: seconds * 3)) return false;
  return left <= Duration(seconds: seconds) &&
      left > const Duration(milliseconds: 800);
}

/// A sleep timer: when [until] comes the music stops, at once or, with
/// [finishSong], once the song playing then is over ([waiting] from then on).
class SleepTimer {
  const SleepTimer(this.until, this.finishSong, {this.waiting = false});

  final DateTime until;
  final bool finishSong;
  final bool waiting;

  SleepTimer get toWait => SleepTimer(until, finishSong, waiting: true);

  Duration left(DateTime now) =>
      until.isAfter(now) ? until.difference(now) : Duration.zero;
}
