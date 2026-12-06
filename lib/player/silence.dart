// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:just_waveform/just_waveform.dart';
import 'package:path/path.dart' as p;

import '../cut/wave.dart';

/// Milliseconds without sound at the start and at the end of a song.
class Silences {
  const Silences(this.startMs, this.endMs, [this.level = 0]);

  final int startMs, endMs;

  /// How loud the song is: the mean peak of its sounding slices, 0 to 1.
  final double level;

  static const none = Silences(0, 0);
}

/// The quiet stretches around the sound, from the peaks of each slice (0 to 1).
/// Only silence reaching the very start or the very end counts, so a hidden
/// track after a long pause is never cut. Short ones are ignored.
Silences findSilences(
  List<double> peaks, {
  required double sliceMs,
  required double threshold,
  int minStartMs = 400,
  int minEndMs = 1500,
}) {
  final first = peaks.indexWhere((v) => v > threshold);
  if (first < 0) return Silences.none;
  final sounding = [
    for (final v in peaks)
      if (v > threshold) v,
  ];
  final level = sounding.reduce((a, b) => a + b) / sounding.length;
  final last = peaks.lastIndexWhere((v) => v > threshold);
  final start = (first * sliceMs).round();
  final end = ((peaks.length - 1 - last) * sliceMs).round();
  return Silences(
    start >= minStartMs ? start : 0,
    end >= minEndMs ? end : 0,
    level,
  );
}

/// Finds the silences of files, one at a time, and remembers them.
class Silencer {
  Silencer(this.store, this.temp);

  /// Where the answers are kept between launches.
  final File store;
  final Directory temp;

  /// Peak under which a slice is silent: about −40 dB, or −50 dB if careful.
  static double thresholdFor({required bool careful}) => careful ? 0.003 : 0.01;
  static const _slice = 50.0;

  Map<String, dynamic>? _known;
  Future<void> _turn = Future.value();
  Timer? _saving;

  Map<String, dynamic> get _entries {
    if (_known != null) return _known!;
    try {
      _known = jsonDecode(store.readAsStringSync()) as Map<String, dynamic>;
    } catch (_) {
      _known = {};
    }
    return _known!;
  }

  /// Null when the file cannot be read.
  Future<Silences?> of(String path, {required bool careful}) async {
    final file = File(path);
    final FileStat stat;
    try {
      stat = file.statSync();
      if (stat.type == FileSystemEntityType.notFound) return null;
    } catch (_) {
      return null;
    }
    final saved = _entries[path];
    if (saved is Map &&
        saved['size'] == stat.size &&
        saved['modified'] == stat.modified.millisecondsSinceEpoch &&
        saved['careful'] == careful &&
        saved['level'] != null) {
      return Silences(
        saved['start'] as int,
        saved['end'] as int,
        (saved['level'] as num).toDouble(),
      );
    }
    // One analysis at a time: each one is heavy.
    final turn = _turn;
    final mine = Completer<void>();
    _turn = mine.future;
    await turn;
    try {
      final found = await _analyse(file, careful);
      if (found != null) {
        _entries[path] = {
          'size': stat.size,
          'modified': stat.modified.millisecondsSinceEpoch,
          'careful': careful,
          'start': found.startMs,
          'end': found.endMs,
          'level': found.level,
        };
        _later();
      }
      return found;
    } finally {
      mine.complete();
    }
  }

  Future<Silences?> _analyse(File file, bool careful) async {
    final out = File(p.join(temp.path, 'silence.wave'));
    try {
      await JustWaveform.extract(
        audioInFile: file,
        waveOutFile: out,
        zoom: const WaveformZoom.pixelsPerSecond(20),
      ).firstWhere((v) => v.progress >= 1).timeout(const Duration(seconds: 90));
      final peaks = parsePeaks(await out.readAsBytes());
      if (peaks.isEmpty) return null;
      return findSilences(
        peaks,
        sliceMs: _slice,
        threshold: thresholdFor(careful: careful),
      );
    } catch (_) {
      return null;
    } finally {
      if (out.existsSync()) out.deleteSync();
    }
  }

  void _later() {
    _saving?.cancel();
    _saving = Timer(const Duration(seconds: 5), () {
      try {
        store.writeAsStringSync(jsonEncode(_entries));
      } catch (_) {
        // Recomputed next time.
      }
    });
  }
}
