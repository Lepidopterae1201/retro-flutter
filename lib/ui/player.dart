// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import '../i18n.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../lyrics/ui.dart';
import '../player/mix.dart';
import '../cast/ui.dart';
import '../spoken/chapters.dart';
import '../tags/ui.dart';
import 'common.dart';
import 'playlists.dart' show askName;

/// The song being played, above the bottom bar.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer(this.app, {super.key});

  final App app;

  @override
  Widget build(BuildContext context) {
    final handler = app.handler;
    return StreamBuilder<MediaItem?>(
      stream: handler.mediaItem,
      builder: (context, current) {
        final item = current.data;
        if (item == null) return const SizedBox.shrink();
        return Material(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              StreamBuilder<Duration>(
                stream: handler.player.positionStream,
                builder: (context, position) {
                  final total = item.duration?.inMilliseconds ?? 0;
                  return LinearProgressIndicator(
                    minHeight: 2,
                    value: total == 0
                        ? 0
                        : ((position.data?.inMilliseconds ?? 0) / total).clamp(
                            0.0,
                            1.0,
                          ),
                  );
                },
              ),
              ListTile(
                leading: Cover(item.id),
                title: Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  item.artist ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    fullscreenDialog: true,
                    builder: (_) => PlayerPage(app),
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PlayButton(app),
                    handler.station != null
                        ? IconButton(
                            tooltip: tr('Arrêter la radio'),
                            onPressed: handler.stopRadio,
                            icon: const Icon(Icons.stop),
                          )
                        : IconButton(
                            tooltip: tr('Suivant'),
                            onPressed: handler.skipToNext,
                            icon: const Icon(Icons.skip_next),
                          ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class PlayButton extends StatelessWidget {
  const PlayButton(this.app, {super.key, this.size = 24});

  final App app;
  final double size;

  @override
  Widget build(BuildContext context) => StreamBuilder<bool>(
    stream: app.handler.player.playingStream,
    builder: (context, playing) => IconButton(
      tooltip: playing.data == true ? tr('Pause') : tr('Lecture'),
      iconSize: size,
      onPressed: playing.data == true ? app.handler.pause : app.handler.play,
      icon: Icon(playing.data == true ? Icons.pause : Icons.play_arrow),
    ),
  );
}

/// Full screen: cover, position, controls, and the queue below on demand.
class PlayerPage extends StatefulWidget {
  const PlayerPage(this.app, {super.key});

  final App app;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  double? dragged;

  Widget _live() {
    final handler = widget.app.handler;
    return Scaffold(
      appBar: AppBar(
        actions: [SleepButton(widget.app), CastButton(widget.app)],
      ),
      body: SafeArea(
        child: StreamBuilder<MediaItem?>(
          stream: handler.mediaItem,
          builder: (context, current) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.radio, size: 96),
                  const SizedBox(height: 24),
                  Text(
                    current.data?.title ?? '',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  Text(current.data?.artist ?? '', textAlign: TextAlign.center),
                  const SizedBox(height: 24),
                  PlayButton(widget.app, size: 56),
                  TextButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      handler.stopRadio();
                    },
                    icon: const Icon(Icons.stop),
                    label: Text(tr('Arrêter la radio')),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final handler = widget.app.handler;
    final colors = Theme.of(context).colorScheme;
    if (handler.station != null) return _live();
    return Scaffold(
      appBar: AppBar(
        actions: [
          CastButton(widget.app),
          SleepButton(widget.app),
          StreamBuilder<MediaItem?>(
            stream: handler.mediaItem,
            builder: (context, current) =>
                _SpeedAndChapters(widget.app, current.data),
          ),
          IconButton(
            tooltip: tr('Paroles'),
            icon: const Icon(Icons.lyrics),
            onPressed: () {
              final item = handler.mediaItem.value;
              if (item == null) return;
              Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => LyricsPage(widget.app, item),
                ),
              );
            },
          ),
          StreamBuilder<MediaItem?>(
            stream: handler.mediaItem,
            builder: (context, current) => current.data == null
                ? const SizedBox.shrink()
                : LikeButton(widget.app, current.data!.id),
          ),
          IconButton(
            tooltip: tr('Tags, commentaires, marqueurs'),
            icon: const Icon(Icons.label),
            onPressed: () {
              final item = handler.mediaItem.value;
              if (item == null) return;
              Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => SongNotesPage(
                    widget.app,
                    path: item.id,
                    title: item.title,
                    artist: item.artist ?? '',
                  ),
                ),
              );
            },
          ),
          IconButton(
            tooltip: tr('File d’attente'),
            icon: const Icon(Icons.queue_music),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              showDragHandle: true,
              builder: (_) => FractionallySizedBox(
                heightFactor: 0.8,
                child: Column(
                  children: [
                    _SaveQueue(widget.app),
                    Expanded(child: QueueList(widget.app)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: StreamBuilder<MediaItem?>(
          stream: handler.mediaItem,
          builder: (context, current) {
            final item = current.data;
            if (item == null) return const SizedBox.shrink();
            final total = item.duration ?? Duration.zero;
            return Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Expanded(
                    child: LayoutBuilder(
                      // Swiping the cover changes of song.
                      builder: (context, box) => GestureDetector(
                        onHorizontalDragEnd: (drag) {
                          final speed = drag.primaryVelocity ?? 0;
                          if (speed < -200) handler.skipToNext();
                          if (speed > 200) handler.previousSong();
                        },
                        child: Center(
                          child: Cover(item.id, size: box.biggest.shortestSide),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    item.title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  Text(
                    item.artist ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  StreamBuilder<Duration>(
                    stream: handler.player.positionStream,
                    builder: (context, position) {
                      final max = total.inMilliseconds.toDouble();
                      final at =
                          (dragged ??
                                  position.data?.inMilliseconds.toDouble() ??
                                  0)
                              .clamp(0.0, max);
                      return Column(
                        children: [
                          Slider(
                            value: at,
                            max: max,
                            semanticFormatterCallback: (v) =>
                                time(Duration(milliseconds: v.round())),
                            onChanged: (v) => setState(() => dragged = v),
                            onChangeEnd: (v) async {
                              await handler.seek(
                                Duration(milliseconds: v.round()),
                              );
                              setState(() => dragged = null);
                            },
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(time(Duration(milliseconds: at.round()))),
                                Text(time(total)),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  StreamBuilder<PlaybackState>(
                    stream: handler.playbackState,
                    builder: (context, state) {
                      final shuffle = handler.shuffle;
                      final repeat = handler.player.loopMode;
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          IconButton(
                            tooltip: tr('Aléatoire'),
                            color: shuffle ? colors.primary : null,
                            onPressed: handler.toggleShuffle,
                            icon: const Icon(Icons.shuffle),
                          ),
                          IconButton(
                            tooltip: tr('Précédent'),
                            iconSize: 36,
                            onPressed: handler.skipToPrevious,
                            icon: const Icon(Icons.skip_previous),
                          ),
                          PlayButton(widget.app, size: 56),
                          IconButton(
                            tooltip: tr('Suivant'),
                            iconSize: 36,
                            onPressed: handler.skipToNext,
                            icon: const Icon(Icons.skip_next),
                          ),
                          IconButton(
                            tooltip: tr('Répéter'),
                            color: repeat == LoopMode.off
                                ? null
                                : colors.primary,
                            onPressed: handler.cycleRepeat,
                            icon: Icon(
                              repeat == LoopMode.one
                                  ? Icons.repeat_one
                                  : Icons.repeat,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// The speed, and the chapters of files that have some.
class _SpeedAndChapters extends StatefulWidget {
  const _SpeedAndChapters(this.app, this.item);

  final App app;
  final MediaItem? item;

  @override
  State<_SpeedAndChapters> createState() => _SpeedAndChaptersState();
}

class _SpeedAndChaptersState extends State<_SpeedAndChapters> {
  List<Chapter> chapters = [];

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(_SpeedAndChapters old) {
    super.didUpdateWidget(old);
    if (old.item?.id != widget.item?.id) _read();
  }

  Future<void> _read() async {
    setState(() => chapters = []);
    final id = widget.item?.id;
    if (id == null) return;
    final found = await chaptersOf(id);
    if (mounted && widget.item?.id == id) setState(() => chapters = found);
  }

  void _show() {
    final handler = widget.app.handler;
    final current = chapters.lastIndexWhere(
      (c) => c.start <= handler.player.position,
    );
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          for (var i = 0; i < chapters.length; i++)
            ListTile(
              selected: i == current,
              leading: Text(time(chapters[i].start)),
              title: Text(
                chapters[i].title.isEmpty
                    ? tr('Chapitre {0}', [i + 1])
                    : chapters[i].title,
              ),
              onTap: () {
                handler.seek(chapters[i].start);
                Navigator.pop(context);
              },
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (chapters.isNotEmpty)
          IconButton(
            tooltip: tr('Chapitres'),
            icon: const Icon(Icons.list),
            onPressed: _show,
          ),
        PopupMenuButton<double>(
          tooltip: tr('Vitesse'),
          icon: const Icon(Icons.speed),
          onSelected: (speed) {
            if (item == null) return;
            widget.app.spoken.setSpeed(item.id, speed);
            widget.app.handler.applySpeed();
          },
          itemBuilder: (context) => [
            for (final speed in [0.75, 1.0, 1.25, 1.5, 1.75, 2.0])
              CheckedPopupMenuItem(
                value: speed,
                checked:
                    item != null && widget.app.spoken.speedOf(item.id) == speed,
                child: Text('×$speed'),
              ),
          ],
        ),
      ],
    );
  }
}

/// Tap to play, hold the handle to move, swipe to remove.
class QueueList extends StatelessWidget {
  const QueueList(this.app, {super.key});

  final App app;

  @override
  Widget build(BuildContext context) {
    final handler = app.handler;
    return StreamBuilder<List<MediaItem>>(
      stream: handler.queue,
      builder: (context, queue) => StreamBuilder<int?>(
        stream: handler.player.currentIndexStream,
        builder: (context, current) {
          final items = queue.data ?? const <MediaItem>[];
          return ReorderableListView.builder(
            buildDefaultDragHandles: false,
            itemCount: items.length,
            onReorder: (from, to) =>
                handler.move(from, to > from ? to - 1 : to),
            itemBuilder: (context, i) => Dismissible(
              key: ValueKey('$i-${items[i].id}'),
              onDismissed: (_) => handler.removeQueueItemAt(i),
              child: ListTile(
                selected: i == current.data,
                title: Text(
                  items[i].title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [
                    if (current.data != null && i == current.data! + 1)
                      tr('À suivre'),
                    items[i].artist ?? '',
                  ].join(' · '),
                  maxLines: 1,
                ),
                onTap: () => handler.skipToQueueItem(i),
                trailing: ReorderableDragStartListener(
                  index: i,
                  child: const Icon(Icons.drag_handle),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The sleep timer: stops the music after a while, or after the song then
/// playing if asked to.
class SleepButton extends StatelessWidget {
  const SleepButton(this.app, {super.key});

  final App app;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<SleepTimer?>(
    valueListenable: app.handler.sleep,
    builder: (context, timer, _) => IconButton(
      tooltip: tr('Minuteur'),
      icon: Icon(timer == null ? Icons.bedtime_outlined : Icons.bedtime),
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => _SleepSheet(app),
      ),
    ),
  );
}

class _SleepSheet extends StatefulWidget {
  const _SleepSheet(this.app);

  final App app;

  @override
  State<_SleepSheet> createState() => _SleepSheetState();
}

class _SleepSheetState extends State<_SleepSheet> {
  late int minutes = widget.app.handler.sleepMinutes;
  late bool finish = widget.app.handler.sleepFinish;

  String _left(SleepTimer timer) {
    if (timer.waiting) return tr('Arrêt à la fin du titre');
    final left = timer.left(DateTime.now());
    return tr('Arrêt dans {0}', [time(left + const Duration(seconds: 1))]);
  }

  @override
  Widget build(BuildContext context) {
    final handler = widget.app.handler;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ValueListenableBuilder<SleepTimer?>(
          valueListenable: handler.sleep,
          builder: (context, timer, _) => StreamBuilder<int>(
            // Redrawn each second for the countdown.
            stream: Stream.periodic(const Duration(seconds: 1), (i) => i),
            builder: (context, _) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  timer == null ? tr('Minuteur') : _left(timer),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final m in [5, 10, 15, 30, 45, 60, 90])
                      ChoiceChip(
                        label: Text('$m min'),
                        selected: minutes == m,
                        onSelected: (_) => setState(() => minutes = m),
                      ),
                  ],
                ),
                ListTile(
                  title: Text(tr('Durée : {0} min', [minutes])),
                  subtitle: Slider(
                    value: minutes.toDouble().clamp(1, 180),
                    min: 1,
                    max: 180,
                    divisions: 179,
                    label: '$minutes min',
                    onChanged: (v) => setState(() => minutes = v.round()),
                  ),
                ),
                SwitchListTile(
                  title: Text(tr('Finir le titre en cours')),
                  subtitle: Text(
                    tr(
                      'À l’heure dite, la musique s’arrête à la fin du titre.',
                    ),
                  ),
                  value: finish,
                  onChanged: (v) => setState(() => finish = v),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (timer != null)
                      TextButton(
                        onPressed: () {
                          handler.cancelSleep();
                          Navigator.pop(context);
                        },
                        child: Text(tr('Annuler le minuteur')),
                      ),
                    FilledButton(
                      onPressed: () {
                        handler.startSleep(minutes, finishSong: finish);
                        Navigator.pop(context);
                      },
                      child: Text(
                        timer == null ? tr('Démarrer') : tr('Modifier'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Keeps the queue as a playlist.
class _SaveQueue extends StatelessWidget {
  const _SaveQueue(this.app);

  final App app;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: TextButton.icon(
        icon: const Icon(Icons.playlist_add),
        label: Text(tr('Enregistrer en playlist')),
        onPressed: () async {
          final messenger = ScaffoldMessenger.of(context);
          final paths = [for (final i in app.handler.queue.value) i.id];
          if (paths.isEmpty) return;
          final day = DateTime.now().toIso8601String().substring(0, 10);
          final name = await askName(
            context,
            tr('Nouvelle playlist'),
            tr('File d’attente du {0}', [day]),
          );
          if (name == null) return;
          final id = await app.playlists.create(name);
          final added = await app.playlists.add(id, paths);
          messenger.showSnackBar(
            SnackBar(content: Text(tr('Ajouté : {0}', [added]))),
          );
        },
      ),
    ),
  );
}
