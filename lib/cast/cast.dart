// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import '../i18n.dart';
import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;

import '../data/covers.dart';
import '../jam/network.dart';
import '../player/handler.dart';
import 'keep.dart';
import 'server.dart';

/// Google Cast. The player of the phone stays in charge of the queue and plays
/// silently; the device follows it, and is followed for the exact position.
class Cast extends ChangeNotifier {
  Cast(this.handler) {
    if (Platform.isAndroid) _channel.setMethodCallHandler(_event);
  }

  final Handler handler;
  static const _channel = MethodChannel('retro_phalene/cast');
  static const _reason = 'Diffusion en cours';

  /// Devices found, by identifier.
  Map<String, String> devices = {};

  /// The name of the device connected, null without one.
  String? device;
  double volume = 0;
  String? error;

  CastServer? _server;
  final _following = <StreamSubscription<Object?>>[];
  String? _loaded;
  String? _remote;

  /// Until then, what the device says may be older than what it was told.
  DateTime _told = DateTime(0);
  DateTime _corrected = DateTime(0);

  AudioPlayer get _player => handler.player;

  Future<void> scan() => _call('scan');
  Future<void> stopScan() => _call('stopScan');
  Future<void> connect(String id) => _call('connect', id);
  Future<void> disconnect() => _call('disconnect');

  Future<void> setVolume(double value) {
    volume = value;
    notifyListeners();
    return _call('volume', value);
  }

  Future<void> _call(String method, [Object? argument]) async {
    try {
      await _channel.invokeMethod<void>(method, argument);
    } on PlatformException catch (e) {
      error = e.message;
      notifyListeners();
    }
  }

  Future<void> _event(MethodCall call) async {
    switch (call.method) {
      case 'devices':
        devices = Map<String, String>.from(call.arguments as Map);
      case 'session':
        await _session(call.arguments as String?);
      case 'status':
        _status(Map<String, Object?>.from(call.arguments as Map));
        return;
      case 'failed':
        error = tr('La connexion à l’appareil a échoué');
    }
    notifyListeners();
  }

  Future<void> _session(String? name) async {
    if ((name == null) == (device == null)) {
      device = name;
      return;
    }
    device = name;
    error = null;
    if (name != null) {
      _server = CastServer();
      await _server!.start();
      await Awake.hold(_reason);
      await _player.setVolume(0);
      _following.addAll([
        handler.mediaItem.listen(_follow),
        _player.playingStream.listen((playing) {
          _told = DateTime.now();
          _call(playing ? 'play' : 'pause');
        }),
        _player.speedStream.listen((speed) => _call('speed', speed)),
        _player.positionDiscontinuityStream.listen((d) {
          if (d.reason == PositionDiscontinuityReason.seek &&
              DateTime.now().difference(_corrected).inSeconds >= 1) {
            _told = DateTime.now();
            _call('seek', d.event.updatePosition.inMilliseconds);
          }
        }),
      ]);
    } else {
      for (final s in _following) {
        await s.cancel();
      }
      _following.clear();
      _loaded = _remote = null;
      // The phone must not start blaring when the television goes away.
      await _player.pause();
      await _player.setVolume(1);
      await _server?.stop();
      _server = null;
      await Awake.release(_reason);
    }
  }

  Future<void> _follow(MediaItem? item) async {
    final server = _server;
    if (server == null || item == null || item.id == _loaded) return;
    _loaded = item.id;
    _told = DateTime.now();
    final live = item.extras?['radio'] == true;
    String url = item.id;
    String? image;
    var type = 'audio/mpeg';
    if (!live) {
      type = castTypes[p.extension(item.id).toLowerCase()] ?? type;
      final cover = await Covers.of(item.id);
      final address = pickLocal(await candidates())?.address;
      if (address == null) {
        error = tr('Aucun réseau Wi-Fi');
        return notifyListeners();
      }
      if (_loaded != item.id) return;
      (url, image) = server.offer(address, File(item.id), cover);
    }
    await _call('load', {
      'url': url,
      'type': type,
      'title': item.title,
      'artist': item.artist ?? '',
      'image': image,
      'position': live ? 0 : _player.position.inMilliseconds,
      'playing': _player.playing,
      'live': live,
      'speed': _player.speed,
    });
  }

  void _status(Map<String, Object?> status) {
    final state = status['state'] as String;
    volume = status['volume'] as double;
    final before = _remote;
    _remote = state;
    if (DateTime.now().difference(_told).inSeconds < 4) return;
    // Paused or resumed with the remote control of the television.
    if (state == 'paused' && before == 'playing' && _player.playing) {
      handler.pause();
    } else if (state == 'playing' && before == 'paused' && !_player.playing) {
      handler.play();
    } else if (state == 'playing' &&
        _player.playing &&
        handler.station == null) {
      final there = Duration(milliseconds: status['position'] as int);
      if ((there - _player.position).abs() > const Duration(seconds: 2)) {
        _corrected = DateTime.now();
        _player.seek(there);
      }
    }
  }
}
