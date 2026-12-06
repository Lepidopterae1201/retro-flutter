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

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart' show ValueNotifier, debugPrint;
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/covers.dart';
import '../data/database.dart';
import '../data/grouping.dart';
import '../radio/stations.dart';
import '../spoken/spoken.dart';
import '../tags/logic.dart';
import 'effects.dart';
import 'mix.dart';
import 'silence.dart';
import 'order.dart';

MediaItem itemOf(Song song) => MediaItem(
  id: song.path,
  title: song.title,
  artist: artistOf(song),
  album: song.album,
  duration: song.durationMs > 0
      ? Duration(milliseconds: song.durationMs)
      : null,
);

/// Whether what was playing at [event] has since come to its end.
bool reachedEnd(PlaybackEvent event, DateTime now) {
  final duration = event.duration;
  if (duration == null) return false;
  final position = event.updatePosition + now.difference(event.updateTime);
  return position >= duration - const Duration(seconds: 5);
}

/// The queue and its playback, with system controls and the screen off.
///
/// The queue is always in the order it will be played: shuffling rearranges it.
class Handler extends BaseAudioHandler with SeekHandler, QueueHandler {
  Handler() {
    player.playbackEventStream.listen(
      (_) => _publish(),
      onError: (Object e, StackTrace s) {},
    );
    player.playingStream.listen((playing) {
      _publish();
      counter.playing(playing);
      _keeper?.cancel();
      if (playing) {
        // Kept often: the application can be closed without warning.
        _keeper = Timer.periodic(const Duration(seconds: 5), (_) {
          counter.check();
          _remember();
          save();
        });
      } else {
        _remember();
        save();
      }
    });
    player.sequenceStateStream.listen(_follow);
    player.durationStream.listen((duration) {
      final item = mediaItem.value;
      if (item != null && duration != null && item.duration != duration) {
        if (item.duration == null) counter.lasts(duration);
        mediaItem.add(item.copyWith(duration: duration));
      }
    });
    player.loopModeStream.listen((_) => _publish());
    player.positionStream.listen(_maybeMix);
    player.processingStateStream.listen((state) {
      if (state == ProcessingState.ready && !_effectsApplied) {
        _effectsApplied = true;
        effects.apply();
      }
      // The queue came to its end: nothing left to wait for.
      if (state == ProcessingState.completed) cancelSleep();
    });
    player.playingStream.listen((playing) {
      final ghost = _ghost;
      if (ghost != null) playing ? ghost.play() : ghost.pause();
    });
    player.icyMetadataStream.listen((icy) {
      final item = mediaItem.value;
      final title = icy?.info?.title?.trim();
      if (station != null && item != null && title != null) {
        mediaItem.add(item.copyWith(artist: title));
      }
    });
    // A song repeating is listened to again.
    player.positionDiscontinuityStream.listen((d) {
      if (sleep.value?.waiting == true &&
          d.reason == PositionDiscontinuityReason.autoAdvance) {
        _stopAfterSong();
      }
      // Heard to its end: it starts over next time. The library also reports
      // an advance when the queue is replaced, hence the check of where it was.
      final previous = d.previousEvent.currentIndex;
      if (d.reason == PositionDiscontinuityReason.autoAdvance &&
          !_busy &&
          station == null &&
          previous != null &&
          previous < queue.value.length &&
          reachedEnd(d.previousEvent, DateTime.now())) {
        spoken?.forget(queue.value[previous].id);
      }
      if (d.reason == PositionDiscontinuityReason.autoAdvance &&
          player.loopMode == LoopMode.one) {
        _count(mediaItem.value);
      }
    });
  }

  final effects = Effects();
  bool _effectsApplied = false;
  late final player = AudioPlayer(audioPipeline: effects.pipeline);

  /// Seconds of crossfade between songs; 0 for none.
  final crossfade = ValueNotifier<int>(0);
  static const _crossfadeKey = 'crossfade';
  static const _lastKey = 'crossfade_last';

  /// The length used when the crossfade is switched on again.
  int crossfadeLast = 6;

  /// Told before a crossfade: false while casting or in a Jam.
  bool Function() mixAllowed = () => true;

  /// Skips the quiet start or end of songs, once found.
  Silencer? silencer;
  final silenceEnd = ValueNotifier<bool>(false);
  final silenceStart = ValueNotifier<bool>(false);
  final silenceCareful = ValueNotifier<bool>(false);
  final normalize = ValueNotifier<bool>(false);

  // Loud songs are lowered to this mean peak; quiet ones are left alone.
  static const _target = 0.25;
  double _gain = 1, _ghostGain = 1;

  double _gainOf(String id) {
    final level = _silences[id]?.level ?? 0;
    if (!normalize.value || level < 0.01) return 1;
    return (_target / level).clamp(0.3, 1.0);
  }

  /// Sets the volume of the song playing, unless a crossfade or the Cast owns it.
  void _applyGain() {
    if (_ghost != null || _fader != null || !mixAllowed()) return;
    player.setVolume(_gain);
  }

  void _regain(MediaItem? item) {
    if (item == null || mediaItem.value?.id != item.id) return;
    _gain = _gainOf(item.id);
    _applyGain();
  }

  final _silences = <String, Silences>{};

  Future<void> setSilence({
    bool? end,
    bool? start,
    bool? careful,
    bool? level,
  }) async {
    normalize.value = level ?? normalize.value;
    silenceEnd.value = end ?? silenceEnd.value;
    silenceStart.value = start ?? silenceStart.value;
    if (careful != null && careful != silenceCareful.value) {
      silenceCareful.value = careful;
      // What was found with the other threshold is not valid.
      _silences.clear();
    }
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool('silence_end', silenceEnd.value);
    await preferences.setBool('silence_start', silenceStart.value);
    await preferences.setBool('silence_careful', silenceCareful.value);
    await preferences.setBool('normalize_volume', normalize.value);
    _gain = _gainOf(mediaItem.value?.id ?? '');
    _applyGain();
    // The song playing is looked at now.
    _prepareSilences(player.sequenceState);
  }

  /// Starts the music when headphones or a car are connected.
  final resumeOnDevice = ValueNotifier<bool>(false);

  Future<void> setResumeOnDevice(bool on) async {
    resumeOnDevice.value = on;
    await (await SharedPreferences.getInstance()).setBool(
      'resume_on_device',
      on,
    );
  }

  /// Finds the songs asked for by voice or by a search in a car.
  Future<List<MediaItem>> Function(String query, Map<String, dynamic>? extras)?
  finder;

  @override
  Future<List<MediaItem>> search(
    String query, [
    Map<String, dynamic>? extras,
  ]) async => await finder?.call(query, extras) ?? [];

  @override
  Future<void> playFromSearch(
    String query, [
    Map<String, dynamic>? extras,
  ]) async {
    final found = await search(query, extras);
    if (found.isNotEmpty) await playAll(found);
  }

  /// Gives the entries under a node of the tree shown to cars.
  Future<List<MediaItem>> Function(String parent)? browse;

  // What each node last gave: a song chosen there plays with its neighbours.
  final _browsed = <String, List<MediaItem>>{};

  @override
  Future<List<MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) async {
    final found = await browse?.call(parentMediaId) ?? [];
    _browsed[parentMediaId] = [
      for (final item in found)
        if (item.playable ?? true) item,
    ];
    return found;
  }

  @override
  Future<void> playFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async {
    for (final list in _browsed.values) {
      final at = list.indexWhere((i) => i.id == mediaId);
      if (at >= 0) return playAll(list, index: at);
    }
    // Unknown: a file still there is played alone.
    if (File(mediaId).existsSync()) {
      await playAll([MediaItem(id: mediaId, title: p.basename(mediaId))]);
    }
  }

  /// The sleep timer running, if any.
  final sleep = ValueNotifier<SleepTimer?>(null);
  Timer? _sleeper, _fader;

  /// What the timer was last set to, offered again next time.
  int sleepMinutes = 30;
  bool sleepFinish = false;

  Future<void> startSleep(int minutes, {required bool finishSong}) async {
    cancelSleep();
    sleepMinutes = minutes;
    sleepFinish = finishSong;
    sleep.value = SleepTimer(
      DateTime.now().add(Duration(minutes: minutes)),
      finishSong,
    );
    _sleeper = Timer.periodic(const Duration(seconds: 1), (_) => _checkSleep());
    final preferences = await SharedPreferences.getInstance();
    await preferences.setInt('sleep_minutes', minutes);
    await preferences.setBool('sleep_finish', finishSong);
  }

  void cancelSleep() {
    _sleeper?.cancel();
    _sleeper = null;
    if (_fader != null) {
      _fader!.cancel();
      _fader = null;
      player.setVolume(_gain);
    }
    sleep.value = null;
  }

  void _checkSleep() {
    final timer = sleep.value;
    if (timer == null || timer.waiting) return;
    if (timer.left(DateTime.now()) > Duration.zero) return;
    if (timer.finishSong && player.playing && station == null) {
      _endMix();
      sleep.value = timer.toWait;
    } else {
      _fadeAndStop();
    }
  }

  /// Softly: the volume goes down over five seconds, then the music stops.
  void _fadeAndStop() {
    cancelSleep();
    if (!player.playing) return;
    // While casting the volume of the phone is already off.
    if (!mixAllowed()) {
      pause();
      return;
    }
    final watch = Stopwatch()..start();
    _fader = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      final done = watch.elapsedMilliseconds / 5000;
      if (done >= 1) {
        timer.cancel();
        _fader = null;
        player.pause().then((_) => player.setVolume(_gain));
      } else {
        player.setVolume((1 - done) * _gain);
      }
    });
  }

  /// The song that had to be finished is over: stops before the next one.
  void _stopAfterSong() {
    cancelSleep();
    pause();
    player.seek(Duration.zero);
  }

  // The song being left plays on in this player while the next one arrives.
  AudioPlayer? _ghost;
  Timer? _mixer;
  int? _mixed;

  Future<void> setCrossfade(int seconds) async {
    if (seconds > 0) crossfadeLast = seconds;
    crossfade.value = seconds;
    if (seconds == 0) _endMix();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setInt(_crossfadeKey, seconds);
    await preferences.setInt(_lastKey, crossfadeLast);
  }

  void _maybeMix(Duration position) {
    final index = player.currentIndex;
    final items = queue.value;
    if (index == null || _mixed == index || _busy || station != null) return;
    if (sleep.value?.waiting == true) return;
    if (!player.playing || player.loopMode == LoopMode.one) return;
    if (!mixAllowed() || index >= items.length) return;
    final hasNext =
        index + 1 < items.length && items.length > 1 ||
        player.loopMode == LoopMode.all && items.length > 1;
    // Spoken files are not mixed: they resume where they were left.
    final spokenNow = spoken?.isSpoken(items[index].id) ?? false;
    final next = index + 1 < items.length ? items[index + 1] : items.first;
    final spokenNext = spoken?.isSpoken(next.id) ?? false;
    if (spokenNow || spokenNext) return;
    final total = player.duration;
    if (total == null) return;
    // The end that counts is the last sound, when asked.
    final tail = Duration(
      milliseconds: silenceEnd.value
          ? _silences[items[index].id]?.endMs ?? 0
          : 0,
    );
    final usable = total - tail;
    if (crossfade.value > 0) {
      if (!shouldMix(
        seconds: crossfade.value,
        duration: usable,
        position: position,
        hasNext: hasNext,
      )) {
        return;
      }
      _mixed = index;
      _mix(items[index], next);
    } else if (tail > Duration.zero &&
        hasNext &&
        position >= usable - const Duration(milliseconds: 100)) {
      // No crossfade: the next song follows the last sound.
      _mixed = index;
      skipToNext();
    }
  }

  Future<void> _mix(MediaItem old, MediaItem next) async {
    final seconds = crossfade.value;
    final ghost = AudioPlayer();
    _ghost = ghost;
    _ghostGain = _gain;
    try {
      await ghost.setFilePath(old.id);
      // Loading took time: the song went on meanwhile.
      if (_ghost != ghost) return ghost.dispose();
      await ghost.seek(player.position);
      if (_ghost != ghost || !player.playing) return _endMix();
      await player.setVolume(0);
      unawaited(ghost.play());
      await player.seekToNext();
    } catch (e, s) {
      debugPrint('mix: failed $e\n$s');
      return _endMix();
    }
    debugPrint('mix: ramp started');
    final watch = Stopwatch()..start();
    _mixer?.cancel();
    _mixer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      final done = watch.elapsedMilliseconds / (seconds * 1000);
      final (leaving, arriving) = mixVolumes(done);
      ghost.setVolume(leaving * _ghostGain);
      player.setVolume(arriving * _gain);
      if (done >= 1) _endMix();
    });
  }

  /// Stops a crossfade, at once: the volume of the song playing is restored.
  void _endMix() {
    _mixer?.cancel();
    _mixer = null;
    final ghost = _ghost;
    _ghost = null;
    if (ghost != null) {
      ghost.stop().whenComplete(ghost.dispose);
      player.setVolume(_gain);
    }
  }

  /// Told each time a song has been heard long enough.
  void Function(MediaItem)? onListen;
  late final counter = ListenCounter<MediaItem>((i) => onListen?.call(i));

  /// Where spoken files were left, and the speeds.
  Spoken? spoken;

  /// The radio being listened to; the queue of music waits meanwhile.
  Station? station;

  void _remember() {
    final item = mediaItem.value;
    if (item == null || station != null || _busy) return;
    if (player.processingState == ProcessingState.ready) {
      spoken?.keep(item.id, player.position, item.duration);
    }
  }

  Future<void> applySpeed() async {
    final item = mediaItem.value;
    if (item == null) return;
    await player.setSpeed(station != null ? 1 : spoken?.speedOf(item.id) ?? 1);
  }

  Future<void> playStation(Station next) async {
    if (station == null) {
      _remember();
      await save();
    }
    station = next;
    counter.begin(null, Duration.zero);
    final item = MediaItem(
      id: next.url,
      title: next.name,
      artist: next.details,
      extras: const {'radio': true},
    );
    queue.add([item]);
    mediaItem.add(item);
    await player.setSpeed(1);
    await player.setAudioSource(AudioSource.uri(Uri.parse(next.url)));
    unawaited(player.play());
  }

  /// Back to the music as it was left.
  Future<void> stopRadio() async {
    if (station == null) return;
    await player.stop();
    station = null;
    queue.add([]);
    mediaItem.add(null);
    await restore();
  }

  void _count(MediaItem? item) =>
      counter.begin(item, item?.duration ?? Duration.zero);
  static const _saved = 'queue';

  // Kept apart from the queue: they outlast it.
  static const _shuffled = 'shuffle';
  static const _repeated = 'repeat';

  bool shuffle = false;

  /// The order before shuffling, to come back to it.
  List<String> _original = [];

  /// True while the queue is being rebuilt: nothing in between counts.
  bool _busy = false;
  Timer? _keeper;

  AudioSource _source(MediaItem item) => AudioSource.file(item.id, tag: item);

  void _follow(SequenceState state) {
    if (_busy || station != null) return;
    queue.add([for (final s in state.sequence) s.tag as MediaItem]);
    final current = state.currentSource?.tag as MediaItem?;
    if (current != null && current.id != mediaItem.value?.id) {
      mediaItem.add(current);
      _count(current);
      _addCover(current);
      final spot = spoken?.position(current.id) ?? Duration.zero;
      // Reached by itself or by skipping: back where it was left.
      // The position of the player may still be that of the previous file.
      if (spot > Duration.zero) player.seek(spot);
      applySpeed();
      save();
      _gain = _gainOf(current.id);
      _applyGain();
      _prepareSilences(state);
    }
  }

  /// Learns the silences of the song and of the next one, then skips an intro.
  void _prepareSilences(SequenceState state) {
    if (!(silenceEnd.value || silenceStart.value || normalize.value)) return;
    final current = state.currentSource?.tag as MediaItem?;
    final at = state.currentIndex;
    final next = at != null && at + 1 < state.sequence.length
        ? state.sequence[at + 1].tag as MediaItem
        : null;
    _learn(current).then((_) {
      _skipIntro(current);
      _regain(current);
    });
    _learn(next);
  }

  Future<void> _learn(MediaItem? item) async {
    final silencer = this.silencer;
    if (item == null || silencer == null || _silences.containsKey(item.id)) {
      return;
    }
    if (station != null || (spoken?.isSpoken(item.id) ?? false)) return;
    final found = await silencer.of(item.id, careful: silenceCareful.value);
    if (found != null) _silences[item.id] = found;
  }

  void _skipIntro(MediaItem? item) {
    if (item == null || !silenceStart.value || station != null) return;
    if (mediaItem.value?.id != item.id) return;
    final start = _silences[item.id]?.startMs ?? 0;
    if (start > 0 && player.position < Duration(milliseconds: start)) {
      player.seek(Duration(milliseconds: start));
    }
  }

  /// The system only takes a picture from an address: it is written aside.
  Future<void> _addCover(MediaItem item) async {
    try {
      final bytes = await Covers.of(item.id);
      if (bytes == null) return;
      final folder = await getTemporaryDirectory();
      final file = File(p.join(folder.path, 'cover-${item.id.hashCode}'));
      if (!file.existsSync()) await file.writeAsBytes(bytes);
      final current = mediaItem.value;
      if (current?.id == item.id) {
        mediaItem.add(current!.copyWith(artUri: file.uri));
      }
    } catch (_) {
      // The song plays without its picture.
    }
  }

  Future<void> _rebuild(Future<void> Function() change) async {
    _busy = true;
    try {
      await change();
    } finally {
      _busy = false;
      _follow(player.sequenceState);
      _publish();
      await save();
    }
  }

  /// Replaces the queue and starts at [index].
  Future<void> playAll(
    List<MediaItem> items, {
    int index = 0,
    bool? shuffle,
    bool play = true,
  }) async {
    if (items.isEmpty) return;
    _endMix();
    _remember();
    station = null;
    // A given order is for this queue only; asking for shuffle is a choice.
    if (shuffle == true) await _keepShuffle(true);
    final mixed = shuffle ?? await _chosenShuffle();
    this.shuffle = mixed;
    _original = [for (final i in items) i.id];
    final ordered = mixed ? shuffled(items, index) : items;
    await _rebuild(
      () => player.setAudioSources(
        ordered.map(_source).toList(),
        initialIndex: mixed ? 0 : index,
        initialPosition: spoken?.position(items[index].id),
      ),
    );
    await applySpeed();
    // Chosen again: it counts again.
    _count(mediaItem.value);
    // Playing only completes when the music stops: not awaited otherwise.
    if (play) await player.play();
  }

  /// Plays [item] from [at], for a marker.
  Future<void> playAt(MediaItem item, Duration at) async {
    await playAll([item], play: false);
    await player.seek(at);
    await player.play();
  }

  Future<void> clear() async {
    _endMix();
    await player.stop();
    await player.clearAudioSources();
    queue.add([]);
    mediaItem.add(null);
    await (await SharedPreferences.getInstance()).remove(_saved);
  }

  Future<void> toggleShuffle() async {
    final items = queue.value;
    final index = player.currentIndex;
    shuffle = !shuffle;
    await _keepShuffle(shuffle);
    if (items.isEmpty || index == null) return _publish();
    final current = items[index];
    final List<MediaItem> target;
    if (shuffle) {
      _original = [for (final i in items) i.id];
      target = shuffled(items, index);
    } else {
      target = unshuffled(items, _original, (i) => i.id);
    }
    final at = target.indexOf(current);
    // Everything around the current song is replaced, so it keeps playing.
    await _rebuild(() async {
      if (index + 1 < items.length) {
        await player.removeAudioSourceRange(index + 1, items.length);
      }
      if (index > 0) await player.removeAudioSourceRange(0, index);
      await player.insertAudioSources(
        0,
        target.sublist(0, at).map(_source).toList(),
      );
      await player.addAudioSources(
        target.sublist(at + 1).map(_source).toList(),
      );
    });
  }

  Future<void> _keepShuffle(bool value) async =>
      (await SharedPreferences.getInstance()).setBool(_shuffled, value);

  Future<bool> _chosenShuffle() async =>
      (await SharedPreferences.getInstance()).getBool(_shuffled) ?? shuffle;

  /// Back to the chosen shuffle, after a queue that had to keep its order.
  Future<void> recallShuffle() async {
    if (await _chosenShuffle() != shuffle) await toggleShuffle();
  }

  Future<void> playNext(MediaItem item) => playNextAll([item]);

  Future<void> playNextAll(List<MediaItem> items) =>
      _insert((player.currentIndex ?? -1) + 1, items);

  @override
  Future<void> addQueueItem(MediaItem mediaItem) => addAll([mediaItem]);

  Future<void> addAll(List<MediaItem> items) =>
      _insert(queue.value.length, items);

  Future<void> _insert(int index, List<MediaItem> items) async {
    await stopRadio();
    if (queue.value.isEmpty) return playAll(items);
    await player.insertAudioSources(index, items.map(_source).toList());
    await save();
  }

  @override
  Future<void> removeQueueItemAt(int index) async {
    await player.removeAudioSourceAt(index);
    await save();
  }

  Future<void> move(int from, int to) async {
    await player.moveAudioSource(from, to);
    await save();
  }

  Future<void> save() async {
    // An empty queue must not erase the one waiting to be restored.
    if (_busy || station != null || queue.value.isEmpty) return;
    final text = jsonEncode({
      'items': [
        for (final i in queue.value)
          {
            'id': i.id,
            'title': i.title,
            'artist': i.artist,
            'album': i.album,
            'duration': i.duration?.inMilliseconds,
          },
      ],
      'index': player.currentIndex ?? 0,
      'position': player.position.inMilliseconds,
      'shuffle': shuffle,
      'original': _original,
      'repeat': player.loopMode.index,
    });
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_saved, text);
  }

  /// Brings the last queue back, paused. Files that disappeared are dropped.
  Future<void> restore() async {
    final preferences = await SharedPreferences.getInstance();
    // The choices come back even without a queue to restore.
    crossfade.value = preferences.getInt(_crossfadeKey) ?? 0;
    crossfadeLast = preferences.getInt(_lastKey) ?? 6;
    sleepMinutes = preferences.getInt('sleep_minutes') ?? 30;
    resumeOnDevice.value = preferences.getBool('resume_on_device') ?? false;
    silenceEnd.value = preferences.getBool('silence_end') ?? false;
    silenceStart.value = preferences.getBool('silence_start') ?? false;
    silenceCareful.value = preferences.getBool('silence_careful') ?? false;
    normalize.value = preferences.getBool('normalize_volume') ?? false;
    sleepFinish = preferences.getBool('sleep_finish') ?? false;
    shuffle = preferences.getBool(_shuffled) ?? shuffle;
    final repeat = preferences.getInt(_repeated);
    if (repeat != null) await player.setLoopMode(LoopMode.values[repeat]);
    _publish();
    final text = preferences.getString(_saved);
    if (text == null || queue.value.isNotEmpty) return;
    try {
      final saved = jsonDecode(text) as Map<String, dynamic>;
      final all = [
        for (final i in saved['items'] as List)
          MediaItem(
            id: i['id'] as String,
            title: i['title'] as String,
            artist: i['artist'] as String?,
            album: i['album'] as String?,
            duration: i['duration'] == null
                ? null
                : Duration(milliseconds: i['duration'] as int),
          ),
      ];
      final index = saved['index'] as int;
      final current = index < all.length ? all[index].id : null;
      final items = all.where((i) => File(i.id).existsSync()).toList();
      if (items.isEmpty) return;
      final found = items.indexWhere((i) => i.id == current);
      // The choice made in the player wins over what the last queue was.
      shuffle =
          preferences.getBool(_shuffled) ??
          saved['shuffle'] as bool? ??
          shuffle;
      _original = [...?(saved['original'] as List?)?.cast<String>()];
      if (_original.isEmpty) _original = [for (final i in items) i.id];
      if (repeat == null) {
        await player.setLoopMode(LoopMode.values[saved['repeat'] as int? ?? 0]);
      }
      await _rebuild(
        () => player.setAudioSources(
          items.map(_source).toList(),
          initialIndex: found < 0 ? 0 : found,
          initialPosition: Duration(
            milliseconds: found < 0 ? 0 : saved['position'] as int,
          ),
        ),
      );
    } catch (_) {
      // A damaged save only costs the old queue.
    }
  }

  void _publish() {
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          player.playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {MediaAction.seek},
        processingState: switch (player.processingState) {
          ProcessingState.idle => AudioProcessingState.idle,
          ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          ProcessingState.ready => AudioProcessingState.ready,
          ProcessingState.completed => AudioProcessingState.completed,
        },
        playing: player.playing,
        updatePosition: player.position,
        speed: player.speed,
        queueIndex: player.currentIndex,
        shuffleMode: shuffle
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
        repeatMode: switch (player.loopMode) {
          LoopMode.off => AudioServiceRepeatMode.none,
          LoopMode.one => AudioServiceRepeatMode.one,
          LoopMode.all => AudioServiceRepeatMode.all,
        },
      ),
    );
  }

  Future<void> cycleRepeat() async {
    await player.setLoopMode(switch (player.loopMode) {
      LoopMode.off => LoopMode.all,
      LoopMode.all => LoopMode.one,
      LoopMode.one => LoopMode.off,
    });
    await (await SharedPreferences.getInstance()).setInt(
      _repeated,
      player.loopMode.index,
    );
    await save();
  }

  @override
  Future<void> play() {
    // Live: resuming goes back to what is on air.
    final live = station;
    return live == null ? player.play() : playStation(live);
  }

  @override
  Future<void> pause() => player.pause();

  @override
  Future<void> seek(Duration position) {
    _endMix();
    return player.seek(position);
  }

  /// "Repeat one" repeats at the end of a song, not when asked to change.
  Future<void> _change(Future<void> Function() skip) async {
    final one = player.loopMode == LoopMode.one;
    if (one) await player.setLoopMode(LoopMode.all);
    await skip();
    if (one) await player.setLoopMode(LoopMode.one);
  }

  @override
  Future<void> skipToNext() {
    _endMix();
    _remember();
    return _change(player.seekToNext);
  }

  /// Back to the start first, to the previous song if already there.
  @override
  Future<void> skipToPrevious() =>
      player.position.inSeconds > 3 ? seek(Duration.zero) : previousSong();

  Future<void> previousSong() {
    _endMix();
    _remember();
    return _change(player.seekToPrevious);
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    _endMix();
    _remember();
    await player.seek(Duration.zero, index: index);
    await player.play();
  }

  @override
  Future<void> stop() async {
    _endMix();
    _remember();
    await save();
    await player.stop();
    await super.stop();
  }
}
