import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../lyrics/ui.dart';
import '../tags/ui.dart';
import 'common.dart';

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
                    IconButton(
                      tooltip: 'Suivant',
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
      tooltip: playing.data == true ? 'Pause' : 'Lecture',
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

  @override
  Widget build(BuildContext context) {
    final handler = widget.app.handler;
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            tooltip: 'Paroles',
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
          IconButton(
            tooltip: 'Tags, commentaires, marqueurs',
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
            tooltip: 'File d’attente',
            icon: const Icon(Icons.queue_music),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              showDragHandle: true,
              builder: (_) => FractionallySizedBox(
                heightFactor: 0.8,
                child: QueueList(widget.app),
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
                            tooltip: 'Aléatoire',
                            color: shuffle ? colors.primary : null,
                            onPressed: handler.toggleShuffle,
                            icon: const Icon(Icons.shuffle),
                          ),
                          IconButton(
                            tooltip: 'Précédent',
                            iconSize: 36,
                            onPressed: handler.skipToPrevious,
                            icon: const Icon(Icons.skip_previous),
                          ),
                          PlayButton(widget.app, size: 56),
                          IconButton(
                            tooltip: 'Suivant',
                            iconSize: 36,
                            onPressed: handler.skipToNext,
                            icon: const Icon(Icons.skip_next),
                          ),
                          IconButton(
                            tooltip: 'Répéter',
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
                      'À suivre',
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
