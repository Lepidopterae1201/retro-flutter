import 'package:flutter/material.dart';

import '../data/covers.dart';
import '../data/database.dart';
import '../data/filters.dart';
import '../data/grouping.dart';
import '../data/library.dart';
import '../data/playlists.dart';
import '../data/search_history.dart';
import '../player/handler.dart';
import 'navigation.dart';
import 'playlists.dart';
import 'theme.dart';

/// What every page needs.
class App {
  App(
    this.library,
    this.handler,
    this.navigation,
    this.theme,
    this.filters,
    this.playlists,
    this.history,
  );

  final Library library;
  final Handler handler;
  final Navigation navigation;
  final Accent theme;
  final Filters filters;
  final PlaylistStore playlists;
  final SearchHistory history;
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
  const SongList(
    this.app,
    this.songs, {
    super.key,
    this.header = true,
    this.onPlay,
    this.onRemove,
    this.onMove,
  });

  final App app;
  final List<Song> songs;
  final bool header;
  final VoidCallback? onPlay;

  /// Set for the songs of a playlist.
  final void Function(Song)? onRemove;

  /// When set, songs can be dragged to another place.
  final void Function(int from, int to)? onMove;

  void _play(int index, {bool shuffle = false}) {
    onPlay?.call();
    app.handler.playAll(
      songs.map(itemOf).toList(),
      index: index,
      shuffle: shuffle,
    );
  }

  Widget _header() => Padding(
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

  Widget _tile(int index) {
    final song = songs[index];
    final menu = SongMenu(app, song, onRemove: onRemove);
    return ListTile(
      key: ValueKey(song.path),
      leading: Cover(song.path),
      title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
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
      trailing: onMove == null
          ? menu
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                menu,
                ReorderableDragStartListener(
                  index: index,
                  child: const Padding(
                    padding: EdgeInsets.all(8),
                    child: Icon(Icons.drag_handle),
                  ),
                ),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final top = header && songs.isNotEmpty;
    if (onMove != null) {
      return ReorderableListView.builder(
        header: top ? _header() : null,
        buildDefaultDragHandles: false,
        itemCount: songs.length,
        onReorder: (from, to) => onMove!(from, to > from ? to - 1 : to),
        itemBuilder: (context, i) => _tile(i),
      );
    }
    final extra = top ? 1 : 0;
    return Scrollbar(
      interactive: true,
      child: ListView.builder(
        itemCount: songs.length + extra,
        itemBuilder: (context, i) => i < extra ? _header() : _tile(i - extra),
      ),
    );
  }
}

class SongMenu extends StatelessWidget {
  const SongMenu(this.app, this.song, {super.key, this.onRemove});

  final App app;
  final Song song;
  final void Function(Song)? onRemove;

  @override
  Widget build(BuildContext context) {
    // The menu's own context is gone once an entry is chosen.
    final page = context;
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
        PopupMenuItem(
          value: () => addToPlaylist(page, app, [song]),
          child: const Text('Ajouter à une playlist'),
        ),
        if (onRemove != null)
          PopupMenuItem(
            value: () => onRemove!(song),
            child: const Text('Retirer de la playlist'),
          ),
      ],
    );
  }
}
