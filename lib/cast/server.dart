// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../jam/server.dart' show byteRange;

const castTypes = {
  '.mp3': 'audio/mpeg',
  '.m4a': 'audio/mp4',
  '.m4b': 'audio/mp4',
  '.mp4': 'audio/mp4',
  '.aac': 'audio/aac',
  '.flac': 'audio/flac',
  '.ogg': 'audio/ogg',
  '.opus': 'audio/ogg',
  '.wav': 'audio/wav',
};

/// Hands the current song, and only it, to the device being cast to. The
/// address cannot be guessed.
class CastServer {
  HttpServer? _server;
  final _token = [
    for (var i = 0, r = Random.secure(); i < 24; i++) r.nextInt(36),
  ].map((n) => n.toRadixString(36)).join();
  File? _song;
  Uint8List? _cover;
  var _number = 0;

  int get port => _server?.port ?? 0;

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.anyIPv4, 0)
      ..listen(_serve);
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
    _song = null;
  }

  /// Makes [song] the one served; returns its address and that of its cover.
  (String, String?) offer(String host, File song, Uint8List? cover) {
    _song = song;
    _cover = cover;
    _number++;
    final base = 'http://$host:$port/$_token/$_number';
    return (
      '$base${p.extension(song.path).toLowerCase()}',
      cover == null ? null : '$base.cover',
    );
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    try {
      final path = request.uri.path;
      final song = _song;
      if (!path.startsWith('/$_token/$_number.') || song == null) {
        response.statusCode = HttpStatus.notFound;
      } else if (path.endsWith('.cover')) {
        final cover = _cover!;
        final png = cover.length > 1 && cover[0] == 0x89 && cover[1] == 0x50;
        response.headers.contentType = ContentType(
          'image',
          png ? 'png' : 'jpeg',
        );
        response.add(cover);
      } else {
        response.headers
          ..set(
            'Content-Type',
            castTypes[p.extension(song.path).toLowerCase()] ?? 'audio/mpeg',
          )
          ..set('Accept-Ranges', 'bytes')
          ..set('Access-Control-Allow-Origin', '*');
        final length = await song.length();
        var start = 0, end = length - 1;
        final header = request.headers.value('range');
        final range = header == null ? null : byteRange(header, length);
        if (range != null) {
          (start, end) = range;
          response.statusCode = HttpStatus.partialContent;
          response.headers.set('Content-Range', 'bytes $start-$end/$length');
        }
        response.contentLength = end - start + 1;
        if (request.method != 'HEAD') {
          await response.addStream(song.openRead(start, end + 1));
        }
      }
      await response.close();
    } catch (_) {
      // The device stopped reading.
    }
  }
}
