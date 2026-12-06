// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import '../i18n.dart';
import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Action;
import 'package:path/path.dart' as p;

import '../data/database.dart';
import '../data/grouping.dart';
import '../data/m3u.dart';
import '../data/playlists.dart';
import '../data/smart.dart';
import '../data/sorting.dart';
import '../player/handler.dart';
import '../tags/ui.dart';
import 'common.dart';
import 'player.dart';
import 'smart.dart';
import 'selection.dart';

void _say(ScaffoldMessengerState messenger, String text) =>
    messenger.showSnackBar(SnackBar(content: Text(text)));

Future<String?> askName(
  BuildContext context,
  String title, [
  String initial = '',
  String? label,
  bool multiline = false,
]) async {
  var name = initial;
  final done = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextFormField(
        initialValue: initial,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(labelText: label ?? tr('Nom')),
        maxLines: multiline ? null : 1,
        keyboardType: multiline ? TextInputType.multiline : null,
        onChanged: (text) => name = text,
        onFieldSubmitted: (_) => Navigator.pop(context, true),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Annuler')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('OK'),
        ),
      ],
    ),
  );
  name = name.trim();
  return done == true && name.isNotEmpty ? name : null;
}

/// Lets the user choose or create a playlist for [songs].
Future<void> addToPlaylist(
  BuildContext context,
  App app,
  List<Song> songs,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final all = await app.playlists.watchAll().first;
  if (!context.mounted) return;
  // -1 asks for a new one.
  var id = await showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => ListView(
      shrinkWrap: true,
      children: [
        ListTile(
          leading: const Icon(Icons.add),
          title: Text(tr('Nouvelle playlist')),
          onTap: () => Navigator.pop(context, -1),
        ),
        for (final (list, size) in all)
          ListTile(
            leading: const Icon(Icons.queue_music),
            title: Text(list.name),
            subtitle: Text(count(size)),
            onTap: () => Navigator.pop(context, list.id),
          ),
      ],
    ),
  );
  if (id == -1) {
    if (!context.mounted) return;
    final name = await askName(context, tr('Nouvelle playlist'));
    id = name == null ? null : await app.playlists.create(name);
  }
  if (id == null) return;
  final added = await app.playlists.add(id, songs.map((s) => s.path));
  _say(
    messenger,
    added == 0 ? tr('Déjà dans la playlist') : tr('Ajouté : {0}', [added]),
  );
}

Future<void> _import(BuildContext context, App app, List<Song> songs) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['m3u', 'm3u8'],
    );
    for (final file in picked) {
      final bytes = await file.readAsBytes();
      String text;
      try {
        text = utf8.decode(bytes);
      } on FormatException {
        text = latin1.decode(bytes);
      }
      final lines = readM3u(text);
      final found = matchM3u(lines, songs.map((s) => s.path));
      final name = p.basenameWithoutExtension(file.name);
      if (found.isEmpty) {
        _say(messenger, tr('{0} : aucun titre retrouvé', [name]));
        continue;
      }
      await app.playlists.add(await app.playlists.create(name), found);
      _say(
        messenger,
        tr('{0} : {1} sur {2} retrouvés', [name, found.length, lines.length]),
      );
    }
  } catch (e) {
    _say(messenger, '$e');
  }
}

class PlaylistsPage extends StatefulWidget {
  const PlaylistsPage(this.app, this.songs, {super.key});

  final App app;

  /// Every song of the library, to match an imported list.
  final List<Song> songs;

  @override
  State<PlaylistsPage> createState() => _PlaylistsPageState();
}

class _PlaylistsPageState extends State<PlaylistsPage> {
  late final lists = widget.app.playlists.watchAll();

  Future<void> _create() async {
    final name = await askName(context, tr('Nouvelle playlist'));
    if (name != null) await widget.app.playlists.create(name);
  }

  /// The songs of several playlists, one after the other.
  Future<List<Song>> _songsOf(List<int> ids) async {
    final byPath = {for (final s in widget.songs) s.path: s};
    return [
      for (final id in ids)
        for (final path in await widget.app.playlists.watchPaths(id).first)
          ?byPath[path],
    ];
  }

  Future<void> _deleteAll(List<int> ids) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Supprimer {0} playlist(s) ?', [ids.length])),
        content: Text(tr('Les fichiers sont conservés.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Annuler')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Supprimer')),
          ),
        ],
      ),
    );
    if (sure != true) return;
    for (final id in ids) {
      await widget.app.playlists.delete(id);
    }
  }

  List<Action<int>> _actions() {
    final handler = widget.app.handler;
    Future<void> with_(
      List<int> ids,
      Future<void> Function(List<MediaItem>) act,
    ) async => act((await _songsOf(ids)).map(itemOf).toList());
    return [
      Action(tr('Supprimer'), _deleteAll, icon: Icons.delete),
      Action(tr('Lire'), (ids) => with_(ids, handler.playAll)),
      Action(tr('Lire ensuite'), (ids) => with_(ids, handler.playNextAll)),
      Action(tr('Ajouter à la file'), (ids) => with_(ids, handler.addAll)),
    ];
  }

  Widget _smartTile(BuildContext context, SmartRule rule) => ListTile(
    leading: CircleAvatar(
      child: Icon(rule.automatic ? Icons.bolt : Icons.auto_awesome),
    ),
    title: Text(rule.name),
    subtitle: Text(rule.automatic ? tr('Automatique') : tr('Intelligente')),
    trailing: rule.automatic
        ? null
        : PopupMenuButton<VoidCallback>(
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => SmartEditor(widget.app, rule: rule),
                  ),
                ),
                child: Text(tr('Modifier la règle')),
              ),
              PopupMenuItem(
                value: () => widget.app.smart.remove(rule.id),
                child: Text(tr('Supprimer')),
              ),
            ],
          ),
    onTap: () => Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => SmartPage(widget.app, rule, widget.songs),
      ),
    ),
  );

  List<(Playlist, int)> _ordered(List<(Playlist, int)>? found) {
    final (key, up) = widget.app.sorting.of('playlists', playlistKeys);
    return sortPlaylists(found ?? [], key, up);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: lists,
    builder: (context, found) => Selectable<int>(
      items: [for (final (list, _) in _ordered(found.data)) list.id],
      actions: _actions(),
      builder: (context, chosen, toggle) => ListenableBuilder(
        listenable: Listenable.merge([widget.app.liked, widget.app.smart]),
        builder: (context, _) => ListView(
          children: [
            _actionsRow(context),
            ..._entries(context, found.data, chosen, toggle),
          ],
        ),
      ),
    ),
  );

  /// The ways to make or reach a playlist, above the list.
  Widget _actionsRow(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
    child: Wrap(
      spacing: 8,
      children: [
        ActionChip(
          avatar: const Icon(Icons.add),
          label: Text(tr('Nouvelle playlist')),
          onPressed: _create,
        ),
        ActionChip(
          avatar: const Icon(Icons.auto_awesome),
          label: Text(tr('Playlist intelligente')),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => SmartEditor(widget.app)),
          ),
        ),
        ActionChip(
          avatar: const Icon(Icons.file_open),
          label: Text(tr('Importer un fichier M3U')),
          onPressed: () => _import(context, widget.app, widget.songs),
        ),
        ActionChip(
          avatar: const Icon(Icons.label),
          label: Text(tr('Mes tags')),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => TagsPage(widget.app, widget.songs),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _likedTile(BuildContext context) => ListTile(
    leading: const CircleAvatar(child: Icon(Icons.favorite)),
    title: Text(tr('Favoris')),
    subtitle: Text(count(widget.app.liked.paths.length)),
    onTap: () => Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => LikedPage(widget.app, widget.songs),
      ),
    ),
  );

  Widget _listTile(
    BuildContext context,
    Playlist list,
    int size,
    Set<int> chosen,
    void Function(int) toggle,
  ) => ListTile(
    selected: chosen.contains(list.id),
    leading: CircleAvatar(
      child: Icon(chosen.contains(list.id) ? Icons.check : Icons.queue_music),
    ),
    title: Text(list.name),
    subtitle: Text(count(size)),
    onTap: chosen.isEmpty
        ? () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => PlaylistPage(widget.app, list.id),
            ),
          )
        : () => toggle(list.id),
    onLongPress: () => toggle(list.id),
  );

  /// One list: the favourites and the automatic ones first, then the
  /// playlists and the smart ones together, in the order chosen.
  List<Widget> _entries(
    BuildContext context,
    List<(Playlist, int)>? found,
    Set<int> chosen,
    void Function(int) toggle,
  ) {
    final (key, up) = widget.app.sorting.of('playlists', playlistKeys);
    // A smart list has no stored size: by size, it follows the others.
    final rows = <(String, int?, Widget)>[
      for (final (list, size) in found ?? <(Playlist, int)>[])
        (list.name, size, _listTile(context, list, size, chosen, toggle)),
      for (final rule in widget.app.smart.all)
        (rule.name, null, _smartTile(context, rule)),
    ];
    rows.sort((a, b) {
      final byName = fold(a.$1).compareTo(fold(b.$1));
      if (key.name != 'count') return up ? byName : -byName;
      final (x, y) = (a.$2, b.$2);
      if (x == null || y == null) {
        if (x == y) return byName;
        return x == null ? 1 : -1;
      }
      final bySize = x.compareTo(y);
      return bySize != 0 ? (up ? bySize : -bySize) : byName;
    });
    return [
      _likedTile(context),
      for (final rule in automaticRules()) _smartTile(context, rule),
      for (final (_, _, tile) in rows) tile,
    ];
  }
}

class PlaylistPage extends StatefulWidget {
  const PlaylistPage(this.app, this.id, {super.key});

  final App app;
  final int id;

  @override
  State<PlaylistPage> createState() => _PlaylistPageState();
}

class _PlaylistPageState extends State<PlaylistPage> {
  late final list = widget.app.playlists.watch(widget.id);
  late final paths = widget.app.playlists.watchPaths(widget.id);
  late final songs = widget.app.library.watchSongs();

  Future<void> _export(String name, List<Song> shown) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final saved = await FilePicker.saveFile(
        fileName: '${name.replaceAll(RegExp(r'[/\\:*?"<>|]'), '_')}.m3u',
        bytes: utf8.encode(writeM3u(shown)),
        mimeType: 'audio/x-mpegurl',
      );
      if (saved != null) _say(messenger, tr('Playlist exportée'));
    } catch (e) {
      _say(messenger, '$e');
    }
  }

  Future<void> _rename(Playlist playlist) async {
    final name = await askName(context, tr('Renommer'), playlist.name);
    if (name != null) await widget.app.playlists.rename(widget.id, name);
  }

  Future<void> _delete(Playlist playlist) async {
    final navigator = Navigator.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Supprimer « {0} » ?', [playlist.name])),
        content: Text(tr('Les fichiers sont conservés.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Annuler')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Supprimer')),
          ),
        ],
      ),
    );
    if (sure != true) return;
    navigator.pop();
    await widget.app.playlists.delete(widget.id);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: list,
    builder: (context, playlist) => StreamBuilder(
      stream: paths,
      builder: (context, order) => StreamBuilder(
        stream: songs,
        builder: (context, all) {
          final info = playlist.data;
          if (info == null || order.data == null || all.data == null) {
            return const Scaffold();
          }
          // A song put in a playlist is shown even if the library hides it.
          final byPath = {for (final s in all.data!) s.path: s};
          final sort = PlaylistSort.of(info.sort);
          final shown = sort.apply([
            for (final path in order.data!) ?byPath[path],
          ]);
          return Scaffold(
            appBar: AppBar(
              title: Text(info.name),
              actions: [
                PopupMenuButton<PlaylistSort>(
                  tooltip: tr('Trier'),
                  icon: const Icon(Icons.sort),
                  onSelected: (s) => widget.app.playlists.sortBy(widget.id, s),
                  itemBuilder: (context) => [
                    for (final s in PlaylistSort.values)
                      CheckedPopupMenuItem(
                        value: s,
                        checked: s == sort,
                        child: Text(s.label),
                      ),
                  ],
                ),
                PopupMenuButton<VoidCallback>(
                  onSelected: (action) => action(),
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: () => _rename(info),
                      child: Text(tr('Renommer')),
                    ),
                    PopupMenuItem(
                      value: () => _export(info.name, shown),
                      child: Text(tr('Exporter en M3U')),
                    ),
                    PopupMenuItem(
                      value: () => _delete(info),
                      child: Text(tr('Supprimer')),
                    ),
                  ],
                ),
              ],
            ),
            body: shown.isEmpty
                ? Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        tr(
                          'Playlist vide. Ajoutez des titres avec leur menu ⋮.',
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : SongList(
                    widget.app,
                    shown,
                    // A playlist shows even what the library hides.
                    canHide: false,
                    onRemove: (s) =>
                        widget.app.playlists.remove(widget.id, s.path),
                    onMove: sort == PlaylistSort.manual
                        ? (from, to) => widget.app.playlists.move(
                            widget.id,
                            shown[from].path,
                            shown[to].path,
                          )
                        : null,
                  ),
            bottomNavigationBar: SafeArea(child: MiniPlayer(widget.app)),
          );
        },
      ),
    ),
  );
}

/// How the songs of a smart list are ordered: by its own rule, or like any song list.
const ruleKey = SortKey('rule', 'Ordre de la règle');
const smartKeys = [ruleKey, ...songKeys];

/// The songs with the heart, shown like a playlist.
class LikedPage extends StatelessWidget {
  const LikedPage(this.app, this.every, {super.key});

  final App app;

  /// Every song of the library.
  final List<Song> every;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr('Favoris')),
      actions: [SortButton(app, 'liked', songKeys)],
    ),
    body: ListenableBuilder(
      listenable: Listenable.merge([app.liked, app.sorting]),
      builder: (context, _) {
        final songs = [
          for (final s in every)
            if (app.liked.has(s.path)) s,
        ];
        final (key, up) = app.sorting.of('liked', songKeys);
        return songs.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    tr(
                      'Aucun favori pour l’instant. Touchez le cœur d’un titre.',
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : SongList(app, sortSongs(songs, key, up), canHide: false);
      },
    ),
    bottomNavigationBar: SafeArea(child: MiniPlayer(app)),
  );
}
