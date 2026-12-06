// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:rxdart/rxdart.dart';

import 'handler.dart';

const _channel = MethodChannel('retro_phalene/widget');

/// Keeps the home screen widget up to date (Android only).
void connectWidget(Handler handler) {
  if (!Platform.isAndroid) return;
  Rx.combineLatest2<MediaItem?, bool, (MediaItem?, bool)>(
    handler.mediaItem,
    handler.playbackState.map((s) => s.playing).distinct(),
    (item, playing) => (item, playing),
  ).debounceTime(const Duration(milliseconds: 300)).listen((state) async {
    final (item, playing) = state;
    try {
      await _channel.invokeMethod<void>('update', {
        'title': item?.title,
        'artist': item?.artist,
        'playing': playing,
        'cover': item?.artUri?.toFilePath(),
      });
    } catch (_) {
      // The widget stays as it was.
    }
  });
}
