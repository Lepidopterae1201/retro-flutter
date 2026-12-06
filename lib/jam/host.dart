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

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../cast/keep.dart';
import '../data/covers.dart';
import '../data/database.dart';
import '../player/handler.dart';
import '../ui/common.dart';
import 'network.dart';
import 'server.dart';
import 'session.dart';

/// Names the folder of the songs sent by guests, which last as long as the Jam.
const jamFolder = 'jam_songs';

bool isGuestSong(String path) => p.basename(p.dirname(path)) == jamFolder;

String _fileName(String title, String artist) {
  final name = '$title - $artist'.replaceAll(
    RegExp(r'[\\/:*?"<>|\x00-\x1f\x7f]'),
    '_',
  );
  return name.length > 120 ? name.substring(0, 120) : name;
}

/// The Jam in progress, if any, between the server and the player.
class JamHost extends ChangeNotifier implements JamPort {
  JamHost(this.app);

  final App app;
  static const _reason = 'Jam en cours';

  JamSession? session;
  JamServer? _server;
  Timer? _watch;
  StreamSubscription<List<Song>>? _library;
  Map<String, Song> _songs = {};

  /// Every song by the number guests know it by.
  final _paths = <int, String>{};
  final _guestItems = <String, MediaItem>{};
  List<String> _copied = [];

  /// The invitation links, null without a network.
  String? localLink, remoteLink;
  String? get link =>
      (session?.remote ?? false) && remoteLink != null ? remoteLink : localLink;
  var _ticks = 0;

  Handler get _player => app.handler;

  Future<Directory> _inbox() async =>
      Directory(p.join((await getTemporaryDirectory()).path, jamFolder));

  /// The player queue is the Jam playlist. The host decides when music starts.
  Future<void> start(String hostName, List<Song> songs) async {
    if (session != null) return;
    final inbox = await _inbox();
    // Files of a Jam that ended abruptly.
    if (inbox.existsSync()) inbox.deleteSync(recursive: true);
    final next = JamSession(hostName);
    final server = JamServer(
      next,
      await rootBundle.loadString('assets/jam/index.html'),
      this,
      inbox,
    );
    await server.start();
    await _player.stopRadio();
    await _player.pause();
    if (songs.isEmpty) {
      await _player.clear();
    } else {
      await _player.playAll(
        songs.map(itemOf).toList(),
        shuffle: false,
        play: false,
      );
    }
    session = next;
    _server = server;
    _library = app.library.watchSongs().listen(
      (all) => _songs = {for (final s in all) s.path: s},
    );
    _copied = [];
    await _refreshLinks();
    _tick();
    // Often enough for listeners to stay close to the host.
    _watch = Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
    await Awake.hold(_reason);
    notifyListeners();
  }

  Future<void> stop() async {
    if (session == null) return;
    session = null;
    _watch?.cancel();
    await _library?.cancel();
    await _server?.stop();
    _server = null;
    await Awake.release(_reason);
    // Guest songs: out of the queue, then off the disk.
    final queue = _player.queue.value;
    final current = _player.player.currentIndex;
    if (current != null &&
        current < queue.length &&
        isGuestSong(queue[current].id)) {
      await _player.pause();
    }
    // An emptied queue would leave its last song shown.
    if (queue.isNotEmpty && queue.every((i) => isGuestSong(i.id))) {
      await _player.clear();
    } else {
      for (var i = queue.length - 1; i >= 0; i--) {
        if (isGuestSong(queue[i].id)) await _player.removeQueueItemAt(i);
      }
    }
    await _player.recallShuffle();
    final inbox = await _inbox();
    if (inbox.existsSync()) inbox.deleteSync(recursive: true);
    _paths.clear();
    opened = {};
    _guestItems.clear();
    localLink = remoteLink = null;
    notifyListeners();
  }

  Future<void> _refreshLinks() async {
    final jam = session;
    final server = _server;
    if (jam == null || server == null) return;
    List<Candidate> found;
    try {
      found = await candidates();
    } on SocketException {
      found = [];
    }
    String? link(InternetAddress? a) => a == null
        ? null
        : 'http://${a.address}:${server.listeningPort}/?code=${jam.code}';
    localLink = link(pickLocal(found));
    remoteLink = link(pickTailscale(found));
  }

  JamTrack _track(MediaItem item) {
    final jam = session!;
    final id = jam.idOf(item.id);
    _paths[id] = item.id;
    return JamTrack(
      id,
      item.title,
      item.artist ?? '',
      item.duration?.inMilliseconds ?? 0,
      jam.owners[id] ?? jam.hostName,
    );
  }

  void _tick() {
    final jam = session;
    if (jam == null) return;
    if (++_ticks % 10 == 0) _refreshLinks();
    final queue = _player.queue.value;
    final ids = [for (final i in queue) '${i.id}\n${i.duration}'];
    if (!listEquals(ids, _copied)) {
      _copied = ids;
      jam.tracks = queue.map(_track).toList();
    }
    final player = _player.player;
    jam.currentIndex = queue.isEmpty ? -1 : player.currentIndex ?? -1;
    final playing =
        player.playing && player.processingState != ProcessingState.completed;
    jam.votes.onCurrentSong(jam.currentId);
    // Once played, a voted song may be voted for again.
    jam.promoted.remove(jam.currentId);
    if (playing && jam.currentId != null) {
      jam.record(jam.tracks[jam.currentIndex]);
    }
    jam.playing = playing;
    jam.votes.onPlaying(playing);
    jam.position = player.position.inMilliseconds;
    jam.positionAt = DateTime.now().millisecondsSinceEpoch;
    notifyListeners();
  }

  /// The playlists guests may pick from, by their numbers.
  Set<int> opened = {};

  /// None closes the choice.
  void offer(Set<int> ids, List<(String, List<Song>)> lists) {
    final jam = session;
    if (jam == null) return;
    opened = ids;
    jam.offer([
      for (final (name, songs) in lists)
        (name, [for (final s in songs) _track(itemOf(s))]),
    ]);
    notifyListeners();
  }

  /// Where [id] is in the queue now, which may differ from the copy.
  int _indexOf(int id) =>
      _player.queue.value.indexWhere((i) => i.id == _paths[id]);

  Future<void> playNextInQueue(int id) async {
    final jam = session;
    final from = _indexOf(id);
    final current = _player.player.currentIndex;
    if (jam == null || current == null || from < 0 || from == current) return;
    await _player.move(from, from > current ? current + 1 : current);
  }

  Future<void> remove(int id) async {
    final from = _indexOf(id);
    if (from >= 0 && from != _player.player.currentIndex) {
      await _player.removeQueueItemAt(from);
    }
  }

  Future<void> playNow(int id) async {
    final index = _indexOf(id);
    if (index >= 0) await _player.skipToQueueItem(index);
  }

  @override
  void perform(JamAction action) {
    unawaited(_perform(action));
  }

  Future<void> _perform(JamAction action) async {
    final jam = session;
    if (jam == null) return;
    switch (action) {
      case Skip(:final currentId):
        if (_indexOf(currentId) == _player.player.currentIndex) {
          await _player.skipToNext();
        }
      // Like the player's own button: back to the start first.
      case Previous(:final currentId):
        if (_indexOf(currentId) == _player.player.currentIndex) {
          await _player.skipToPrevious();
        }
      case SetPlaying(:final playing):
        // Not awaited: playing only completes when the music stops.
        unawaited(playing ? _player.play() : _player.pause());
      case PlayNow(:final id):
        await playNow(id);
      case PlayNext(:final id):
        final from = _indexOf(id);
        final current = _player.player.currentIndex;
        if (from < 0 || current == null || from == current) return;
        final to = promotionTarget(
          [for (final i in _player.queue.value) jam.idOf(i.id)],
          current,
          from,
          jam.promoted,
        );
        jam.promoted.add(id);
        await _player.move(from, to);
    }
    _tick();
  }

  /// Guests' songs, sent or picked, go to the end: a vote can bring one forward.
  Future<void> _enqueue(MediaItem item, String guest) async {
    final jam = session;
    if (jam == null) return;
    jam.owners[jam.idOf(item.id)] = guest;
    if (_player.queue.value.isEmpty) {
      await _player.playAll([item], shuffle: false, play: false);
    } else {
      await _player.addAll([item]);
    }
    _tick();
  }

  // One at a time: two songs must not both start an empty queue.
  Future<void> _adding = Future.value();

  Future<void> _later(Future<void> Function() add) =>
      _adding = _adding.then((_) => add()).catchError((Object _) {});

  @override
  void pick(int id, String guest) {
    _later(() async {
      final song = _songs[_paths[id]];
      if (song != null && _indexOf(id) < 0) {
        await _enqueue(itemOf(song), guest);
      }
      session?.picking.remove(id);
    });
  }

  @override
  Future<bool> accept(File file, String name, String guest) async {
    if (session == null) return false;
    // Whatever the system can play is accepted.
    final probe = AudioPlayer();
    Duration? duration;
    try {
      duration = await probe.setFilePath(file.path);
    } catch (_) {
      return false;
    } finally {
      await probe.dispose();
    }
    if (duration == null || duration <= Duration.zero) return false;
    String? title, artist, album;
    try {
      final tags = readMetadata(file);
      String? clean(String? text) {
        final trimmed = text?.trim() ?? '';
        return trimmed.isEmpty ? null : repairText(trimmed);
      }

      title = clean(tags.title);
      artist = clean(tags.artist);
      album = clean(tags.album);
    } catch (_) {
      // No readable tags: the name of the file will do.
    }
    final item = MediaItem(
      id: file.path,
      title: title ?? repairText(p.basenameWithoutExtension(name)),
      artist: artist ?? guest,
      album: album,
      duration: duration,
    );
    _guestItems[file.path] = item;
    await _later(() => _enqueue(item, guest));
    return true;
  }

  MediaItem? _item(String path) {
    final song = _songs[path];
    return _guestItems[path] ?? (song == null ? null : itemOf(song));
  }

  @override
  JamAudio? audio(int id) {
    final path = _paths[id];
    if (path == null || !File(path).existsSync()) return null;
    final item = _item(path);
    final name = item == null
        ? p.basenameWithoutExtension(path)
        : _fileName(item.title, item.artist ?? '');
    return JamAudio('$name${p.extension(path)}', File(path));
  }

  @override
  Future<Uint8List?> cover(int id) async {
    final path = _paths[id];
    return path == null ? null : Covers.of(path);
  }

  @override
  String? lyrics(int id) {
    final path = _paths[id];
    if (path == null) return null;
    final song = _songs[path];
    final item = _item(path);
    final text = app.lyrics.of(
      path,
      song?.title ?? item?.title ?? '',
      song?.artist ?? item?.artist ?? '',
    );
    return text == null ? null : repairText(text);
  }

  /// Songs sent by guests which they let the host keep.
  List<MediaItem> get keepable {
    final jam = session;
    if (jam == null) return [];
    return [
      for (final item in _guestItems.values)
        if (File(item.id).existsSync() &&
            !jam.keptPrivate.contains(jam.owners[jam.idOf(item.id)]))
          item,
    ];
  }

  /// Copies them to a folder where they stay; returns how many.
  Future<int> keep() async {
    final folder = Directory(
      Platform.isAndroid
          ? '/storage/emulated/0/Music/Jam'
          : p.join(app.documents, 'music', tr('Jam')),
    );
    var kept = 0;
    for (final item in keepable) {
      try {
        folder.createSync(recursive: true);
        final name = _fileName(item.title, item.artist ?? '');
        final extension = p.extension(item.id);
        var target = File(p.join(folder.path, '$name$extension'));
        for (var i = 2; target.existsSync(); i++) {
          target = File(p.join(folder.path, '$name ($i)$extension'));
        }
        await File(item.id).copy(target.path);
        kept++;
      } on FileSystemException {
        // Counted as not kept.
      }
    }
    await app.library.rescan();
    return kept;
  }
}
