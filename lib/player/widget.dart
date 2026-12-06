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
