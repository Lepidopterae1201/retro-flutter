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
import 'package:flutter/material.dart' hide Action;

import '../data/artist_images.dart';
import '../data/covers.dart';
import '../data/database.dart';
import '../data/filters.dart';
import '../data/grouping.dart';
import '../data/library.dart';
import '../data/playlists.dart';
import '../data/search_history.dart';
import '../data/smart.dart';
import '../data/sorting.dart';
import '../cast/cast.dart';
import '../cut/ui.dart';
import '../edit/ui.dart';
import '../jam/host.dart';
import '../lyrics/store.dart';
import '../podcasts/podcasts.dart';
import '../radio/stations.dart';
import '../spoken/spoken.dart';
import '../player/handler.dart';
import '../tags/annotations.dart';
import '../tags/autobackup.dart';
import '../tags/logic.dart';
import '../tags/settings.dart';
import '../tags/ui.dart';
import 'navigation.dart';
import 'playlists.dart';
import 'selection.dart';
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
    this.annotations,
    this.artists,
    this.images,
    this.lyrics,
    this.documents,
    this.favourites,
    this.spoken,
    this.sorting,
    this.smart,
    this.autoBackup,
    this.podcasts,
  );

  final Library library;
  final Handler handler;
  final Navigation navigation;
  final Accent theme;
  final Filters filters;
  final PlaylistStore playlists;
  final SearchHistory history;
  final Annotations annotations;
  final ArtistSettings artists;
  final ArtistImages images;
  final LyricsStore lyrics;

  /// The folder of the application.
  final String documents;
  final Favourites favourites;
  final Spoken spoken;
  final Sorting sorting;
  final SmartStore smart;
  final AutoBackup autoBackup;
  final Podcasts podcasts;

  late final jam = JamHost(this);
  late final cast = Cast(handler);
  late final liked = Liked(annotations);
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

/// What can be done with several songs, or with everything in several groups.
List<Action<K>> songActions<K>(
  BuildContext context,
  App app,
  List<Song> Function(List<K>) songs,
) {
  List<MediaItem> items(List<K> chosen) => songs(chosen).map(itemOf).toList();
  return [
    Action(
      tr('Ajouter à une playlist'),
      (chosen) => addToPlaylist(context, app, songs(chosen)),
      icon: Icons.playlist_add,
    ),
    Action(
      tr('Ajouter aux favoris'),
      (chosen) => app.liked.toggle(songs(chosen).map((s) => s.path)),
      icon: Icons.favorite_border,
    ),
    Action(tr('Lire'), (chosen) => app.handler.playAll(items(chosen))),
    Action(
      tr('Lire ensuite'),
      (chosen) => app.handler.playNextAll(items(chosen)),
    ),
    Action(
      tr('Ajouter à la file'),
      (chosen) => app.handler.addAll(items(chosen)),
    ),
    Action(
      tr('Livre audio / podcast'),
      (c) => app.spoken.toggle(songs(c).map((s) => s.path).toList()),
    ),
    Action(
      tr('Modifier les fichiers'),
      (c) => editTags(context, app, songs(c)),
    ),
    Action(tr('Ajouter un tag'), (c) => tagSongs(context, app, songs(c))),
    Action(tr('Retirer un tag'), (c) => untagSongs(context, app, songs(c))),
    Action(tr('Commenter'), (c) => commentSongs(context, app, songs(c))),
    Action(tr('Séparateurs d’artistes'), (chosen) {
      final names = {
        for (final s in songs(chosen)) ...credits(s.artist, s.title),
      };
      editSeparators(context, app, names.toList());
    }),
  ];
}

/// A menu entry aligned with the others, with a mark after it when it applies.
class MarkedLabel extends StatelessWidget {
  const MarkedLabel(this.label, {super.key, required this.marked});

  final String label;
  final bool marked;

  @override
  Widget build(BuildContext context) => Semantics(
    checked: marked,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: Text(label)),
        if (marked) ...[
          const SizedBox(width: 12),
          const Icon(Icons.check, size: 20),
        ],
      ],
    ),
  );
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
    this.canHide = true,
  });

  final App app;
  final List<Song> songs;
  final bool header;
  final VoidCallback? onPlay;

  /// Set for the songs of a playlist.
  final void Function(Song)? onRemove;

  /// When set, songs can be dragged to another place.
  final void Function(int from, int to)? onMove;

  /// Whether chosen songs can be left out of the library from here.
  final bool canHide;

  void _play(int index, {bool? shuffle}) {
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
          label: Text(tr('Aléatoire')),
        ),
      ],
    ),
  );

  Widget _tile(int index, Set<Song> chosen, void Function(Song) toggle) {
    final song = songs[index];
    final menu = SongMenu(app, song, onRemove: onRemove);
    return ListTile(
      key: ValueKey(song.path),
      selected: chosen.contains(song),
      leading: chosen.contains(song)
          ? const SizedBox.square(
              dimension: 48,
              child: Icon(Icons.check_circle),
            )
          : Cover(song.path),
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
      onTap: chosen.isEmpty ? () => _play(index) : () => toggle(song),
      onLongPress: () => toggle(song),
      trailing: chosen.isNotEmpty
          ? null
          : onMove == null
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
    // The list's own context goes away with some actions.
    final page = context;
    return Selectable<Song>(
      items: songs,
      actions: [
        ...songActions<Song>(page, app, (chosen) => chosen),
        if (canHide)
          Action(tr('Ajouter à la liste noire'), (chosen) {
            for (final song in chosen) {
              app.filters.hide(song.path);
            }
          }),
        if (onRemove != null)
          Action(
            tr('Retirer de la playlist'),
            (chosen) => chosen.forEach(onRemove!),
          ),
      ],
      builder: (context, chosen, toggle) {
        // The bar of actions takes the place of the header.
        final top = header && songs.isNotEmpty && chosen.isEmpty;
        if (onMove != null) {
          return ReorderableListView.builder(
            header: top ? _header() : null,
            buildDefaultDragHandles: false,
            itemCount: songs.length,
            onReorder: (from, to) => onMove!(from, to > from ? to - 1 : to),
            itemBuilder: (context, i) => _tile(i, chosen, toggle),
          );
        }
        final extra = top ? 1 : 0;
        return Scrollbar(
          interactive: true,
          child: ListView.builder(
            itemCount: songs.length + extra,
            itemBuilder: (context, i) =>
                i < extra ? _header() : _tile(i - extra, chosen, toggle),
          ),
        );
      },
    );
  }
}

class SongMenu extends StatelessWidget {
  const SongMenu(this.app, this.song, {super.key, this.onRemove});

  final App app;
  final Song song;
  final void Function(Song)? onRemove;

  void _blacklist(BuildContext page) {
    // Asked first: the song's line goes away with it.
    final messenger = ScaffoldMessenger.of(page);
    app.filters.hide(song.path);
    messenger.showSnackBar(
      SnackBar(
        content: Text(tr('Ajouté à la liste noire')),
        persist: false,
        action: SnackBarAction(
          label: tr('Annuler'),
          onPressed: () => app.filters.show(song.path),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The menu's own context is gone once an entry is chosen.
    final page = context;
    return PopupMenuButton<VoidCallback>(
      onSelected: (action) => action(),
      itemBuilder: (context) => [
        PopupMenuItem(
          value: () => app.handler.playNext(itemOf(song)),
          child: Text(tr('Lire ensuite')),
        ),
        PopupMenuItem(
          value: () => app.handler.addQueueItem(itemOf(song)),
          child: Text(tr('Ajouter à la file')),
        ),
        PopupMenuItem(
          value: () => app.liked.toggle([song.path]),
          child: Text(
            app.liked.has(song.path)
                ? tr('Retirer des favoris')
                : tr('Ajouter aux favoris'),
          ),
        ),
        PopupMenuItem(
          value: () => addToPlaylist(page, app, [song]),
          child: Text(tr('Ajouter à une playlist')),
        ),
        PopupMenuItem(
          value: () => Navigator.push(
            page,
            MaterialPageRoute<void>(
              builder: (_) => SongNotesPage(
                app,
                path: song.path,
                title: song.title,
                artist: song.artist,
              ),
            ),
          ),
          child: Text(tr('Tags, commentaires, marqueurs')),
        ),
        PopupMenuItem(
          value: () => editTags(page, app, [song]),
          child: Text(tr('Modifier le fichier')),
        ),
        PopupMenuItem(
          value: () => openCut(page, app, song),
          child: Text(tr('Découper')),
        ),
        PopupMenuItem(
          value: () => app.spoken.toggle([song.path]),
          child: MarkedLabel(
            tr('Livre audio / podcast'),
            marked: app.spoken.isSpoken(song.path),
          ),
        ),
        PopupMenuItem(
          value: () => _blacklist(page),
          child: Text(tr('Ajouter à la liste noire')),
        ),
        if (onRemove != null)
          PopupMenuItem(
            value: () => onRemove!(song),
            child: Text(tr('Retirer de la playlist')),
          ),
      ],
    );
  }
}

/// Chooses how a page is ordered; choosing the same way again reverses it.
class SortButton extends StatelessWidget {
  const SortButton(this.app, this.page, this.keys, {super.key});

  final App app;
  final String page;
  final List<SortKey> keys;

  @override
  Widget build(BuildContext context) {
    final (current, up) = app.sorting.of(page, keys);
    return PopupMenuButton<SortKey>(
      tooltip: tr('Trier'),
      icon: const Icon(Icons.sort),
      onSelected: (key) => app.sorting.choose(page, keys, key),
      itemBuilder: (context) => [
        for (final key in keys)
          PopupMenuItem(
            value: key,
            child: Row(
              children: [
                Expanded(child: Text(key.label)),
                if (key == current)
                  Icon(
                    up ? Icons.arrow_upward : Icons.arrow_downward,
                    size: 18,
                    semanticLabel: up ? tr('Croissant') : tr('Décroissant'),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The heart of a song: marks it as a favourite.
class LikeButton extends StatelessWidget {
  const LikeButton(this.app, this.path, {super.key});

  final App app;
  final String path;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app.liked,
    builder: (context, _) {
      final liked = app.liked.has(path);
      return IconButton(
        tooltip: liked ? tr('Retirer des favoris') : tr('Ajouter aux favoris'),
        icon: Icon(liked ? Icons.favorite : Icons.favorite_border),
        onPressed: () => app.liked.toggle([path]),
      );
    },
  );
}
