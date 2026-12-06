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
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_waveform/just_waveform.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/covers.dart';
import '../data/database.dart';
import '../edit/device.dart';
import '../edit/writer.dart';
import '../tags/ui.dart';
import '../ui/common.dart';
import 'cutter.dart';
import 'plan.dart';
import 'wave.dart';

/// The shortest selection, in milliseconds.
const _minimum = 500;

void openCut(BuildContext context, App app, Song song) {
  if (!canEdit(song.path) || song.durationMs <= _minimum) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('Seuls les MP3 et M4A se découpent'))),
    );
    return;
  }
  Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => CutPage(app, song)),
  );
}

String _precise(int ms) =>
    '${ms ~/ 60000}:${(ms % 60000 ~/ 100 / 10).toStringAsFixed(1).padLeft(4, '0')}';

/// Keeps or removes a part of a song, then saves a copy or replaces the file.
class CutPage extends StatefulWidget {
  const CutPage(this.app, this.song, {super.key});

  final App app;
  final Song song;

  @override
  State<CutPage> createState() => _CutPageState();
}

class _CutPageState extends State<CutPage> {
  late final duration = widget.song.durationMs;
  late int start = 0;
  late int end = duration;
  bool remove = false;
  bool busy = false;

  /// The loudest sample of each slice of 20 ms, between 0 and 1.
  List<double> peaks = [];
  StreamSubscription<WaveformProgress>? reading;

  final player = AudioPlayer();
  bool loaded = false;
  StreamSubscription<Duration>? positions;
  StreamSubscription<bool>? playings;

  /// Where the listening is, in the result.
  int heard = 0;

  /// Moment of the original being played, negative when nothing is.
  int position = -1;
  bool jumping = false;

  CutPlan get plan => CutPlan(start, end, duration, remove: remove);

  @override
  void initState() {
    super.initState();
    widget.app.handler.pause();
    positions = player
        .createPositionStream(
          minPeriod: const Duration(milliseconds: 20),
          maxPeriod: const Duration(milliseconds: 50),
        )
        .listen(_follow);
    playings = player.playingStream.listen((_) => setState(() {}));
    _readShape();
  }

  Future<void> _readShape() async {
    try {
      final folder = await getTemporaryDirectory();
      final out = File(p.join(folder.path, 'cut.wave'));
      if (!mounted) return;
      reading =
          JustWaveform.extract(
            audioInFile: File(widget.song.path),
            waveOutFile: out,
            zoom: const WaveformZoom.pixelsPerSecond(50),
          ).listen((progress) async {
            if (progress.progress < 1 || !mounted) return;
            final found = parsePeaks(await out.readAsBytes());
            if (mounted) setState(() => peaks = found);
          }, onError: (_) {});
    } catch (_) {
      // The song can still be cut without its picture.
    }
  }

  @override
  void dispose() {
    reading?.cancel();
    positions?.cancel();
    playings?.cancel();
    player.dispose();
    super.dispose();
  }

  void _select(int from, int to) {
    final a = from.clamp(0, duration - _minimum);
    setState(() {
      start = a;
      end = to.clamp(a + _minimum, duration);
    });
    _rewind();
  }

  /// Back to the interesting part: the beginning, or just before the join.
  void _rewind() {
    player.pause();
    setState(() {
      position = -1;
      heard = remove ? max(0, start - 3000) : 0;
    });
  }

  Future<void> _seek(int to) async {
    setState(() => heard = to.clamp(0, plan.length));
    if (loaded) {
      jumping = true;
      await player.seek(Duration(milliseconds: plan.original(heard)));
      jumping = false;
    }
  }

  /// Plays what the result will sound like, skipping what is cut away.
  Future<void> _play() async {
    if (player.playing) return player.pause();
    try {
      await widget.app.handler.pause();
      if (!loaded) {
        await player.setFilePath(widget.song.path);
        loaded = true;
      }
      await _seek(heard >= plan.length ? 0 : heard);
      unawaited(player.play());
    } catch (_) {
      _say(tr('Lecture impossible'));
    }
  }

  void _follow(Duration at) {
    if (!player.playing || jumping || !mounted) return;
    final now = at.inMilliseconds;
    if (remove && now >= start && now < end && end < duration) {
      jumping = true;
      player
          .seek(Duration(milliseconds: end))
          .whenComplete(() => jumping = false);
      return;
    }
    final finished = remove ? end >= duration && now >= start : now >= end;
    if (finished) player.pause();
    setState(() {
      position = now;
      heard = finished ? plan.length : plan.move(now) ?? heard;
    });
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save() async {
    player.pause();
    final replace = await showDialog<bool>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(tr('Enregistrer')),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Créer une copie')),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Remplacer l’original')),
          ),
        ],
      ),
    );
    if (replace == null || !mounted) return;
    final path = widget.song.path;
    if (replace &&
        !await confirm(
          context,
          tr('Remplacer « {0} » ? La partie coupée sera perdue.', [
            p.basename(path),
          ]),
          tr('Remplacer'),
        )) {
      return;
    }
    if (!mounted) return;
    final app = widget.app;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final change = plan;
    setState(() => busy = true);
    try {
      // Let go of the file before writing it.
      await player.stop();
      loaded = false;
      if (replace) {
        final shared = Platform.isAndroid && path.startsWith('/storage/');
        if (shared && !await allowWrite([path])) {
          if (mounted) setState(() => busy = false);
          return;
        }
        await cutInPlace(
          path,
          change,
          keep: shared ? p.join(app.documents, '.edit_backup') : null,
        );
        await app.annotations.cut(path, change.move);
        app.spoken.forget(path);
        Covers.forget(path);
      } else {
        await cutCopy(path, change, app.library.importFolder.path);
      }
      await app.library.rescan();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            replace ? tr('Fichier remplacé') : tr('Copie enregistrée'),
          ),
        ),
      );
      navigator.pop();
    } catch (e) {
      if (mounted) setState(() => busy = false);
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Découpe impossible : {0}', [e]))),
      );
    }
  }

  Widget _handle(String label, int value, void Function(int) move) => Column(
    children: [
      Text('$label ${_precise(value)}'),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: tr('{0} : 0,1 s plus tôt', [label]),
            onPressed: () => move(value - 100),
            icon: const Icon(Icons.remove),
          ),
          IconButton(
            tooltip: tr('{0} : 0,1 s plus tard', [label]),
            onPressed: () => move(value + 100),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final change = plan;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(title: Text(tr('Découper'))),
        body: SafeArea(
          child: AbsorbPointer(
            absorbing: busy,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  '${widget.song.title}\n${widget.song.artist}',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(value: false, label: Text(tr('Garder'))),
                    ButtonSegment(value: true, label: Text(tr('Retirer'))),
                  ],
                  selected: {remove},
                  onSelectionChanged: (s) {
                    setState(() => remove = s.single);
                    _rewind();
                  },
                ),
                const SizedBox(height: 16),
                WaveformSelector(
                  peaks: peaks,
                  duration: duration,
                  start: start,
                  end: end,
                  remove: remove,
                  position: position,
                  onChanged: _select,
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _handle(tr('Début'), start, (v) {
                      _select(min(v, end - _minimum), end);
                    }),
                    _handle(tr('Fin'), end, (v) => _select(start, v)),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  '${_precise(heard)} / ${_precise(change.length)}',
                  textAlign: TextAlign.center,
                ),
                Slider(
                  value: heard.clamp(0, change.length).toDouble(),
                  max: max(change.length, 1).toDouble(),
                  semanticFormatterCallback: (v) => _precise(v.round()),
                  onChanged: (v) => _seek(v.round()),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: tr('Reculer de 5 s'),
                      onPressed: () => _seek(heard - 5000),
                      icon: const Icon(Icons.replay_5),
                    ),
                    IconButton(
                      tooltip: tr('Écouter le résultat'),
                      iconSize: 48,
                      onPressed: _play,
                      icon: Icon(
                        player.playing ? Icons.pause : Icons.play_arrow,
                      ),
                    ),
                    IconButton(
                      tooltip: tr('Avancer de 5 s'),
                      onPressed: () => _seek(heard + 5000),
                      icon: const Icon(Icons.forward_5),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                busy
                    ? const Center(child: CircularProgressIndicator())
                    : FilledButton.icon(
                        // Nothing to save while it is empty or the same song.
                        onPressed: change.length > 0 && change.length < duration
                            ? _save
                            : null,
                        icon: const Icon(Icons.save),
                        label: Text(tr('Enregistrer')),
                      ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The shape of a song with a selection between two handles that can be
/// dragged. A finger held still zooms around the handle.
class WaveformSelector extends StatefulWidget {
  const WaveformSelector({
    super.key,
    required this.peaks,
    required this.duration,
    required this.start,
    required this.end,
    required this.remove,
    required this.position,
    required this.onChanged,
  });

  final List<double> peaks;
  final int duration, start, end, position;
  final bool remove;
  final void Function(int start, int end) onChanged;

  @override
  State<WaveformSelector> createState() => _WaveformSelectorState();
}

class _WaveformSelectorState extends State<WaveformSelector> {
  static const _margin = 12.0;

  bool movingStart = true;

  /// The part of the song on screen while zoomed.
  (int, int)? zoom;
  Timer? hold;
  double heldAt = 0, finger = 0, width = 1;

  (int, int) get shown => zoom ?? (0, widget.duration);

  double get inner => max(width - 2 * _margin, 1);

  double _x(int time) => _margin + inner * (time - shown.$1) / max(shown.$2, 1);

  int _time(double x) => (shown.$1 + ((x - _margin) / inner * shown.$2).round())
      .clamp(0, widget.duration);

  void _touch(double x, {bool first = false}) {
    finger = x;
    if (first) {
      movingStart = (x - _x(widget.start)).abs() < (x - _x(widget.end)).abs();
    }
    // A finger that moves starts the wait again; a trembling one does not.
    if (first || (x - heldAt).abs() > 4) {
      heldAt = x;
      hold?.cancel();
      if (zoom == null) hold = Timer(const Duration(milliseconds: 500), _zoom);
    }
    final time = _time(x);
    movingStart
        ? widget.onChanged(min(time, widget.end - _minimum), widget.end)
        : widget.onChanged(widget.start, max(time, widget.start + _minimum));
  }

  /// Around the handle, which stays under the finger.
  void _zoom() {
    final span = max(min(10000, widget.duration ~/ 4), _minimum * 2);
    if (span >= widget.duration || !mounted) return;
    final fraction = ((finger - _margin) / inner).clamp(0.0, 1.0);
    final handle = movingStart ? widget.start : widget.end;
    HapticFeedback.mediumImpact();
    setState(() => zoom = (handle - (fraction * span).round(), span));
  }

  void _release() {
    hold?.cancel();
    setState(() => zoom = null);
  }

  @override
  void dispose() {
    hold?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      width = box.maxWidth;
      return GestureDetector(
        // Also claims vertical moves: the page must not scroll meanwhile.
        onVerticalDragUpdate: (_) {},
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) => _touch(e.localPosition.dx, first: true),
          onPointerMove: (e) => _touch(e.localPosition.dx),
          onPointerUp: (_) => _release(),
          onPointerCancel: (_) => _release(),
          child: CustomPaint(
            size: Size(width, 160),
            painter: _Shape(this, Theme.of(context).colorScheme),
          ),
        ),
      );
    },
  );
}

class _Shape extends CustomPainter {
  _Shape(this.state, this.colors) : view = state.widget, zoom = state.zoom;

  final _WaveformSelectorState state;
  final WaveformSelector view;
  final (int, int)? zoom;
  final ColorScheme colors;

  static const _bars = 200;

  /// The loudest slice between two moments.
  double _peak(int from, int to) {
    final peaks = view.peaks;
    if (peaks.isEmpty) return 0;
    final first = (from * peaks.length ~/ view.duration).clamp(
      0,
      peaks.length - 1,
    );
    final last = (to * peaks.length ~/ view.duration).clamp(
      first + 1,
      peaks.length,
    );
    var loudest = 0.0;
    for (var i = first; i < last; i++) {
      loudest = max(loudest, peaks[i]);
    }
    return loudest;
  }

  @override
  void paint(Canvas canvas, Size size) {
    const margin = _WaveformSelectorState._margin;
    final middle = size.height / 2;
    final (first, span) = state.shown;
    final step = state.inner / _bars;
    final paint = Paint();
    for (var i = 0; i < _bars; i++) {
      final from = first + span * i ~/ _bars;
      final to = first + span * (i + 1) ~/ _bars;
      if (to <= 0 || from >= view.duration) continue;
      final inside = from >= view.start && from < view.end;
      paint.color = inside != view.remove
          ? colors.primary
          : colors.outlineVariant;
      final half = max(1.0, _peak(from, to) * middle * 0.9);
      final left = margin + i * step;
      canvas.drawRect(
        Rect.fromLTRB(left, middle - half, left + step * 0.8, middle + half),
        paint,
      );
    }
    paint.color = colors.primary;
    for (final (time, knob) in [
      (view.start, margin),
      (view.end, size.height - margin),
    ]) {
      final x = state._x(time);
      if (x < 0 || x > size.width) continue;
      canvas.drawRect(Rect.fromLTRB(x - 1, 0, x + 1, size.height), paint);
      canvas.drawCircle(Offset(x, knob), margin * 0.8, paint);
    }
    if (view.position >= 0) {
      final x = state._x(view.position);
      paint.color = Colors.red;
      canvas.drawRect(Rect.fromLTRB(x - 1, 0, x + 1, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_Shape old) =>
      old.view != view || old.zoom != zoom || old.colors != colors;
}
