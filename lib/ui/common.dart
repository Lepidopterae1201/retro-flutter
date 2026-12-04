import 'package:flutter/material.dart';

import '../data/covers.dart';
import '../data/database.dart';
import '../data/filters.dart';
import '../data/grouping.dart';
import '../data/library.dart';
import '../player/handler.dart';
import 'navigation.dart';
import 'theme.dart';

/// What every page needs.
class App {
  App(this.library, this.handler, this.navigation, this.theme, this.filters);

  final Library library;
  final Handler handler;
  final Navigation navigation;
  final Accent theme;
  final Filters filters;
}

String time(Duration d) {
  final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
  final minutes = d.inMinutes % 60;
  return d.inHours > 0
      ? '${d.inHours}:${minutes.toString().padLeft(2, '0')}:$seconds'
      : '$minutes:$seconds';
}

class Cover extends StatelessWidget {
  const Cover(this.path, {super.key, this.size = 48});

  final String path;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final empty = ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Icon(
        Icons.music_note,
        size: size / 2,
        color: colors.onSurfaceVariant,
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(size / 8),
      child: SizedBox.square(
        dimension: size,
        child: FutureBuilder(
          future: Covers.of(path),
          builder: (context, found) => found.data == null
              ? empty
              : Image.memory(
                  found.data!,
                  fit: BoxFit.cover,
                  cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                      .round(),
                  errorBuilder: (_, _, _) => empty,
                ),
        ),
      ),
    );
  }
}

/// A list of songs: tapping plays the list from there.
class SongList extends StatelessWidget {
  const SongList(this.app, this.songs, {super.key, this.header = true});

  final App app;
  final List<Song> songs;
  final bool header;

  void _play(int index, {bool shuffle = false}) => app.handler.playAll(
    songs.map(itemOf).toList(),
    index: index,
    shuffle: shuffle,
  );

  @override
  Widget build(BuildContext context) {
    final extra = header && songs.isNotEmpty ? 1 : 0;
    return Scrollbar(
      interactive: true,
      child: ListView.builder(
        itemCount: songs.length + extra,
        itemBuilder: (context, position) {
          if (position < extra) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Row(
                children: [
                  Expanded(child: Text(count(songs.length))),
                  FilledButton.tonalIcon(
                    onPressed: () => _play(
                      DateTime.now().microsecondsSinceEpoch % songs.length,
                      shuffle: true,
                    ),
                    icon: const Icon(Icons.shuffle),
                    label: const Text('Aléatoire'),
                  ),
                ],
              ),
            );
          }
          final index = position - extra;
          final song = songs[index];
          return ListTile(
            leading: Cover(song.path),
            title: Text(
              song.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              [
                artistOf(song),
                if (song.durationMs > 0)
                  time(Duration(milliseconds: song.durationMs)),
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () => _play(index),
            trailing: SongMenu(app, song),
          );
        },
      ),
    );
  }
}

class SongMenu extends StatelessWidget {
  const SongMenu(this.app, this.song, {super.key});

  final App app;
  final Song song;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<VoidCallback>(
      onSelected: (action) => action(),
      itemBuilder: (context) => [
        PopupMenuItem(
          value: () => app.handler.playNext(itemOf(song)),
          child: const Text('Lire ensuite'),
        ),
        PopupMenuItem(
          value: () => app.handler.addQueueItem(itemOf(song)),
          child: const Text('Ajouter à la file'),
        ),
      ],
    );
  }
}
