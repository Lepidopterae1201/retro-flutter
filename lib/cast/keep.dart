// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import '../i18n.dart';
import 'dart:io';

import 'package:flutter/services.dart';

/// Keeps the phone serving with the screen off, as long as the Jam or a
/// television needs it. Android only.
class Awake {
  static const _channel = MethodChannel('retro_phalene/jam');
  static final _reasons = <String>[];

  static bool get needed => _reasons.isNotEmpty;

  static Future<void> hold(String reason) async {
    _reasons.add(reason);
    await _apply();
  }

  static Future<void> release(String reason) async {
    _reasons.remove(reason);
    await _apply();
  }

  /// Leaves the screen without closing the application.
  static Future<void> background() => _channel.invokeMethod<void>('background');

  static Future<void> screenOn(bool on) async {
    if (Platform.isAndroid) await _channel.invokeMethod<void>('screen', on);
  }

  static Future<void> _apply() async {
    if (!Platform.isAndroid) return;
    await (_reasons.isEmpty
        ? _channel.invokeMethod<void>('stop')
        : _channel.invokeMethod<void>('start', tr(_reasons.last)));
  }
}
