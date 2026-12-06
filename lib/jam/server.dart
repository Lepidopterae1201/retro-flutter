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
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:qr/qr.dart';

import 'network.dart';
import 'session.dart';
import 'zip.dart';

/// A song of the Jam as a file, to be listened to or downloaded.
class JamAudio {
  const JamAudio(this.name, this.file);

  /// The name under which a guest receives it.
  final String name;
  final File file;
}

/// What the server asks of the application.
abstract class JamPort {
  JamAudio? audio(int id);
  Future<Uint8List?> cover(int id);
  String? lyrics(int id);
  void perform(JamAction action);
  void pick(int id, String guest);

  /// Takes a file sent by a guest; false if it cannot be played.
  Future<bool> accept(File file, String name, String guest);
}

/// First and last byte asked by a Range header; null if it cannot be satisfied.
(int, int)? byteRange(String header, int length) {
  final m = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(header.trim());
  if (m == null) return null;
  final from = int.tryParse(m[1]!), to = int.tryParse(m[2]!);
  if (from == null) {
    if (to == null || to <= 0) return null;
    return (to > length ? 0 : length - to, length - 1);
  }
  final end = to == null || to > length - 1 ? length - 1 : to;
  return from > end ? null : (from, end);
}

String qrSvg(String text) {
  final image = QrImage(
    QrCode(
      payload: QrPayload.fromString(text),
      errorCorrectLevel: QrErrorCorrectLevel.low,
    ),
  );
  final path = StringBuffer();
  final size = image.moduleCount;
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      if (image.isDark(y, x)) path.write('M${x + 4} ${y + 4}h1v1h-1z');
    }
  }
  return '<svg xmlns="http://www.w3.org/2000/svg" '
      'viewBox="0 0 ${size + 8} ${size + 8}">'
      '<rect width="100%" height="100%" fill="#fff"/><path d="$path"/></svg>';
}

class _Refused implements Exception {
  const _Refused(this.status);
  final int status;
}

const _extensions = {'mp3', 'm4a', 'aac', 'flac', 'ogg', 'opus', 'wav'};
const _mimes = {
  'mp3': 'audio/mpeg',
  'm4a': 'audio/mp4',
  'mp4': 'audio/mp4',
  'aac': 'audio/aac',
  'flac': 'audio/flac',
  'ogg': 'audio/ogg',
  'opus': 'audio/ogg',
  'wav': 'audio/wav',
};

/// Serves the guest page and its small JSON API.
class JamServer {
  JamServer(this.session, this.page, this.port, this.inbox);

  final JamSession session;
  final String page;
  final JamPort port;

  /// Where the files sent by guests are kept.
  final Directory inbox;

  static const _maxForm = 4096, maxFile = 100 << 20, _maxTotal = 1 << 30;

  HttpServer? _server;
  int get listeningPort => _server?.port ?? 0;
  var _files = 0;
  var _receiving = 0;

  /// A stable port when possible, any free one otherwise.
  Future<void> start([int preferred = 8765]) async {
    HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.anyIPv4, preferred);
    } on SocketException {
      server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    server.idleTimeout = const Duration(seconds: 30);
    _server = server..listen(_serve);
  }

  Future<void> stop() async => _server?.close(force: true);

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    response.headers.set('Cache-Control', 'no-store');
    try {
      await _route(request);
    } on _Refused catch (e) {
      response.statusCode = e.status;
      // An unread body would spoil the next request on this connection.
      response.persistentConnection = false;
    } catch (_) {
      try {
        response.statusCode = HttpStatus.internalServerError;
      } on StateError {
        // Already being sent.
      }
    }
    try {
      await response.close();
    } catch (_) {
      // The guest left.
    }
  }

  void _text(HttpRequest request, String subtype, String body) {
    request.response.headers.contentType = ContentType(
      subtype == 'json' ? 'application' : 'text',
      subtype,
      charset: 'utf-8',
    );
    request.response.add(utf8.encode(body));
  }

  void _json(HttpRequest request, Object body) =>
      _text(request, 'json', jsonEncode(body));

  String _guest(Map<String, String> params) =>
      session.guestName(params['token'] ?? '') ??
      (throw const _Refused(HttpStatus.unauthorized));

  int _id(Map<String, String> params) =>
      int.tryParse(params['id'] ?? '') ??
      (throw const _Refused(HttpStatus.badRequest));

  bool _inQueue(int id) => session.tracks.any((t) => t.id == id);

  Future<void> _route(HttpRequest request) async {
    final from = request.connectionInfo?.remoteAddress;
    if (from == null || !isAllowed(from, session.remote)) {
      throw const _Refused(HttpStatus.forbidden);
    }
    final path = request.uri.path;
    final get = request.method == 'GET', post = request.method == 'POST';
    if (get && path == '/') return _text(request, 'html', page);

    var params = request.uri.queryParameters;
    // A song is streamed to disk, not read as a form.
    if (post && path != '/api/upload') {
      final body = <int>[];
      await for (final chunk in request) {
        body.addAll(chunk);
        if (body.length > _maxForm) throw const _Refused(HttpStatus.badRequest);
      }
      try {
        params = {...params, ...Uri.splitQueryString(utf8.decode(body))};
      } catch (_) {
        throw const _Refused(HttpStatus.badRequest);
      }
    }
    if (params['code']?.toUpperCase() != session.code) {
      throw const _Refused(HttpStatus.forbidden);
    }

    switch ((request.method, path)) {
      case ('POST', '/api/join'):
        final token =
            session.join(params['name'] ?? '') ??
            (throw const _Refused(HttpStatus.badRequest));
        _json(request, {'token': token});
      case ('POST', '/api/upload'):
        await _upload(request, params);
      case ('POST', '/api/skip' || '/api/choose'):
      case ('POST', '/api/previous' || '/api/pause'):
        final name = _guest(params);
        final id = _id(params);
        // Only songs of the Jam playlist can be asked for.
        if (!_inQueue(id)) return _json(request, _state(name));
        final votes = session.votes..onPlaying(session.playing);
        final action = switch (path) {
          '/api/skip' => votes.requestSkip(name, id),
          '/api/previous' => votes.requestPrevious(name, id),
          '/api/pause' => votes.requestPlaying(name, params['play'] == 'true'),
          _ => votes.requestSong(name, id),
        };
        if (action != null) port.perform(action);
        _json(request, {..._state(name), 'accepted': action != null});
      case ('GET', '/api/state'):
        final name = _guest(params);
        session.votes.saw(name);
        _json(request, _state(name, int.tryParse(params['since'] ?? '')));
      case ('POST', '/api/pick'):
        final name = _guest(params);
        _json(request, {
          'result': _pick(name, int.tryParse(params['id'] ?? '')),
        });
      case ('POST', '/api/say'):
        final name = _guest(params);
        _json(request, {'sent': session.chat.say(name, params['text'] ?? '')});
      case ('POST', '/api/share'):
        final name = _guest(params);
        params['allow'] == 'false'
            ? session.keptPrivate.add(name)
            : session.keptPrivate.remove(name);
        _json(request, _state(name));
      default:
        if (!get) throw const _Refused(HttpStatus.notFound);
        await _media(request, path, params);
    }
  }

  /// Audio goes to the page's player or to a download, so the token travels in
  /// the address.
  Future<void> _media(
    HttpRequest request,
    String path,
    Map<String, String> params,
  ) async {
    const known = {
      '/api/audio', '/api/download', '/api/zip', '/api/cover', //
      '/api/queue', '/api/catalogue', '/api/qr', '/api/lyrics',
    };
    if (!known.contains(path)) throw const _Refused(HttpStatus.notFound);
    final guest = _guest(params);
    final response = request.response;
    switch (path) {
      case '/api/zip':
        final files = <(String, File)>[];
        for (final id in {for (final t in session.tracks) t.id}) {
          if (files.length >= 200 || !session.mayDownload(id, guest)) continue;
          final audio = port.audio(id);
          if (audio == null) continue;
          final number = '${files.length + 1}'.padLeft(2, '0');
          files.add(('$number - ${audio.name}', audio.file));
        }
        if (files.isEmpty) throw const _Refused(HttpStatus.forbidden);
        response.headers.contentType = ContentType('application', 'zip');
        _attachment(response, 'jam.zip');
        await response.addStream(storedZip(files));
        return;
      case '/api/queue':
        return _json(request, {
          'version': session.queueVersion,
          'tracks': _list(session.tracks),
        });
      case '/api/catalogue':
        return _json(request, {
          'version': session.catalogueVersion,
          'tracks': _list(session.catalogue),
          'lists': [
            for (final (name, tracks) in session.lists)
              {
                'name': name,
                'ids': [for (final t in tracks) '${t.id}'],
              },
          ],
        });
      case '/api/qr':
        final host = request.headers.value('host') ?? '';
        if (!RegExp(r'^([0-9.]{7,15}|localhost)(:\d{1,5})?$').hasMatch(host)) {
          throw const _Refused(HttpStatus.badRequest);
        }
        response.headers.contentType = ContentType(
          'image',
          'svg+xml',
          charset: 'utf-8',
        );
        response.write(qrSvg('http://$host/?code=${session.code}'));
        return;
    }
    final id = _id(params);
    if (path == '/api/cover') {
      if (!_inQueue(id) && !session.catalogue.any((t) => t.id == id)) {
        throw const _Refused(HttpStatus.notFound);
      }
      final image =
          await port.cover(id) ?? (throw const _Refused(HttpStatus.notFound));
      final png = image.length > 1 && image[0] == 0x89 && image[1] == 0x50;
      response.headers
        ..contentType = ContentType('image', png ? 'png' : 'jpeg')
        ..set('Cache-Control', 'private, max-age=86400');
      response.add(image);
      return;
    }
    if (path == '/api/lyrics') {
      if (!_inQueue(id)) throw const _Refused(HttpStatus.notFound);
      final text = port.lyrics(id) ?? '';
      return _json(request, {
        'text': text.length > 20000 ? text.substring(0, 20000) : text,
      });
    }
    final listen = path == '/api/audio';
    // Listening only gives what is playing now.
    final allowed = listen
        ? session.listening && id == session.currentId
        : session.mayDownload(id, guest) && _inQueue(id);
    if (!allowed) throw const _Refused(HttpStatus.forbidden);
    final audio = port.audio(id) ?? (throw const _Refused(HttpStatus.notFound));
    final length = await audio.file.length();
    final extension = p.extension(audio.name).replaceFirst('.', '');
    response.headers.set(
      'Content-Type',
      _mimes[extension.toLowerCase()] ?? 'application/octet-stream',
    );
    var start = 0, end = length - 1;
    final header = request.headers.value('range');
    if (listen) response.headers.set('Accept-Ranges', 'bytes');
    if (listen && header != null) {
      (start, end) =
          byteRange(header, length) ??
          (throw const _Refused(HttpStatus.requestedRangeNotSatisfiable));
      response.statusCode = HttpStatus.partialContent;
      response.headers.set('Content-Range', 'bytes $start-$end/$length');
    }
    if (!listen) _attachment(response, audio.name);
    response.contentLength = end - start + 1;
    await response.addStream(audio.file.openRead(start, end + 1));
  }

  void _attachment(HttpResponse response, String name) => response.headers.set(
    'Content-Disposition',
    "attachment; filename*=UTF-8''${Uri.encodeComponent(name)}",
  );

  String _pick(String guest, int? id) {
    if (id == null || !session.catalogue.any((t) => t.id == id)) {
      return 'FAILED';
    }
    if (_inQueue(id) || !session.picking.add(id)) return 'ALREADY';
    if (!session.reserveUpload(guest)) {
      session.picking.remove(id);
      return 'LIMIT';
    }
    port.pick(id, guest);
    return 'ADDED';
  }

  List<Object> _list(List<JamTrack> songs) => [
    for (final t in songs.take(5000))
      {
        // As text, which is what the page expects.
        'id': '${t.id}',
        'title': t.title,
        'artist': t.artist,
        'duration': t.duration,
        'by': t.addedBy,
      },
  ];

  /// [since] is the last message the page has; null when it asks for none.
  Map<String, Object> _state(String guest, [int? since]) {
    final votes = session.votes
      ..onCurrentSong(session.currentId)
      ..onPlaying(session.playing);
    // Where the song is now, not when it was last read.
    final position =
        session.position +
        (session.playing
            ? DateTime.now().millisecondsSinceEpoch - session.positionAt
            : 0);
    return {
      'host': session.hostName,
      'you': guest,
      'playing': session.playing,
      'listening': session.listening,
      'downloads': session.downloads,
      'share': !session.keptPrivate.contains(guest),
      'currentId': '${session.currentId ?? ''}',
      'position': position,
      'messages': [
        if (since != null)
          for (final m in session.chat.since(since))
            {
              'number': m.number,
              'name': m.name,
              'text': m.text,
              'reaction': m.reaction,
            },
      ],
      'control': votes.control.name.toUpperCase(),
      'needed': votes.needed,
      'skipVotes': votes.skipVotes,
      'skipVoted': votes.votedSkip(guest),
      'previousVotes': votes.previousVotes,
      'previousVoted': votes.votedPrevious(guest),
      'pauseVotes': votes.toggleVotes,
      'pauseVoted': votes.votedToggle(guest),
      'guests': session.guests,
      'version': session.queueVersion,
      'currentIndex': session.currentIndex,
      // Only the songs someone voted for.
      'voted': {
        for (final id in votes.chosen)
          '$id': {
            'votes': votes.nextVotes(id),
            'voted': votes.votedNext(guest, id),
          },
      },
      'promoted': [for (final id in session.promoted) '$id'],
      'catalogueName': session.catalogueName,
      'catalogueVersion': session.catalogueVersion,
      'private': session.keptPrivate.toList(),
    };
  }

  Future<void> _upload(HttpRequest request, Map<String, String> params) async {
    final guest = _guest(params);
    if (!session.reserveUpload(guest)) {
      request.response.persistentConnection = false;
      return _json(request, {'result': 'LIMIT'});
    }
    final result = await _receive(request, params['name'] ?? '', guest);
    if (result != 'ADDED') {
      session.cancelUpload(guest);
      request.response.persistentConnection = false;
    }
    _json(request, {'result': result});
  }

  int _used() => !inbox.existsSync()
      ? 0
      : inbox.listSync().whereType<File>().fold(
          0,
          (a, f) => a + f.lengthSync(),
        );

  Future<String> _receive(
    HttpRequest request,
    String name,
    String guest,
  ) async {
    final extension = p.extension(name).replaceFirst('.', '').toLowerCase();
    if (!_extensions.contains(extension)) return 'NOT_AUDIO';
    final length = request.contentLength;
    if (length <= 0 || length > maxFile) return 'TOO_BIG';
    if (_used() + _receiving + length > _maxTotal) return 'FULL';
    inbox.createSync(recursive: true);
    // The name chosen by the guest is never used as a path.
    final file = File(
      p.join(
        inbox.path,
        'song${DateTime.now().microsecondsSinceEpoch}-'
        '${_files++}.$extension',
      ),
    );
    _receiving += length;
    var kept = false;
    try {
      final sink = file.openWrite();
      try {
        await sink.addStream(request);
      } finally {
        await sink.close();
      }
      if (await file.length() != length) return 'FAILED';
      kept = await port.accept(file, name, guest);
      return kept ? 'ADDED' : 'NOT_AUDIO';
    } on IOException {
      // No room left, or the guest left.
      return 'FAILED';
    } finally {
      _receiving -= length;
      if (!kept && file.existsSync()) file.deleteSync();
    }
  }
}
