// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The accent colour and light or dark mode chosen by the user.
class Accent extends ValueNotifier<Color> {
  Accent(this._preferences)
    : mode = ValueNotifier(
        ThemeMode.values.asNameMap()[_preferences.getString(_modeKey)] ??
            ThemeMode.system,
      ),
      super(Color(_preferences.getInt(_key) ?? choices.first.toARGB32()));

  static const _modeKey = 'theme_mode';
  final ValueNotifier<ThemeMode> mode;

  void chooseMode(ThemeMode chosen) {
    mode.value = chosen;
    _preferences.setString(_modeKey, chosen.name);
  }

  static const _key = 'accent';

  /// Said by screen readers, in the order of [choices].
  static const names = [
    'Violet',
    'Bleu',
    'Turquoise',
    'Vert',
    'Jaune',
    'Orange',
    'Rouge',
    'Rose',
  ];
  static const choices = [
    Color(0xFF7C4DFF),
    Color(0xFF2979FF),
    Color(0xFF00897B),
    Color(0xFF43A047),
    Color(0xFFF9A825),
    Color(0xFFEF6C00),
    Color(0xFFE53935),
    Color(0xFFD81B60),
  ];

  final SharedPreferences _preferences;

  void choose(Color color) {
    value = color;
    _preferences.setInt(_key, color.toARGB32());
  }

  static ThemeData of(Color accent, Brightness brightness) => ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
    ),
  );
}
