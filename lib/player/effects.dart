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
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A shape for the equalizer: for a position from 0 (lowest sound) to 1
/// (highest), how far up (+1) or down (−1) the band goes.
class Preset {
  const Preset(this.name, this.shape);

  final String name;
  final double Function(double) shape;
}

final presets = [
  Preset('Plat', (t) => 0),
  Preset('Basses', (t) => t < 0.4 ? 0.8 - t : 0),
  Preset('Aigus', (t) => t > 0.6 ? t - 0.2 : 0),
  Preset('Voix', (t) => t > 0.3 && t < 0.8 ? 0.5 : -0.1),
  Preset('Rock', (t) => t < 0.3 || t > 0.7 ? 0.5 : -0.2),
  Preset('Classique', (t) => t > 0.7 ? 0.4 : 0),
];

/// Gains for [count] bands following [shape], within ±[range] dB.
List<double> gainsFor(Preset preset, int count, double range) => [
  for (var i = 0; i < count; i++)
    (preset.shape(count == 1 ? 0.5 : i / (count - 1)) * range).clamp(
      -range,
      range,
    ),
];

/// The equalizer and the volume boost of the system, on Android only: iOS
/// does not let an application change the sound this way.
class Effects extends ChangeNotifier {
  static bool get supported => !kIsWeb && Platform.isAndroid;

  final equalizer = AndroidEqualizer();
  final loudness = AndroidLoudnessEnhancer();

  AudioPipeline? get pipeline => supported
      ? AudioPipeline(androidAudioEffects: [equalizer, loudness])
      : null;

  SharedPreferences? _preferences;
  bool on = false;

  /// Decibels for each band, once the bands are known.
  List<double> gains = [];

  /// Volume boost in decibels, 0 to 12.
  double boost = 0;
  AndroidEqualizerParameters? parameters;

  void load(SharedPreferences preferences) {
    _preferences = preferences;
    on = preferences.getBool('eq_on') ?? false;
    gains = [
      for (final g in preferences.getStringList('eq_gains') ?? <String>[])
        double.tryParse(g) ?? 0,
    ];
    boost = preferences.getDouble('eq_boost') ?? 0;
  }

  /// Reads the bands of the device and gives them what was chosen. Meant to be
  /// called once something has been loaded in the player.
  Future<void> apply() async {
    if (!supported) return;
    try {
      final found = parameters ??= await equalizer.parameters;
      if (gains.length != found.bands.length) {
        gains = List.filled(found.bands.length, 0);
      }
      await equalizer.setEnabled(on);
      for (final (i, band) in found.bands.indexed) {
        await band.setGain(
          gains[i].clamp(found.minDecibels, found.maxDecibels),
        );
      }
      await loudness.setEnabled(boost > 0);
      await loudness.setTargetGain(boost);
    } catch (_) {
      // Some devices have no equalizer: the music plays as it is.
    }
    notifyListeners();
  }

  Future<void> _save() async {
    final preferences = _preferences;
    if (preferences == null) return;
    await preferences.setBool('eq_on', on);
    await preferences.setStringList('eq_gains', [for (final g in gains) '$g']);
    await preferences.setDouble('eq_boost', boost);
  }

  Future<void> change({bool? enabled, List<double>? bands, double? louder}) {
    on = enabled ?? on;
    gains = bands ?? gains;
    boost = louder ?? boost;
    notifyListeners();
    return Future.wait([apply(), _save()]);
  }
}
