import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../data/database.dart';
import '../data/grouping.dart';
import '../data/m3u.dart';
import '../data/playlists.dart';
import 'common.dart';
import 'player.dart';

void _say(ScaffoldMessengerState messenger, String text) =>
    messenger.showSnackBar(SnackBar(content: Text(text)));

Future<String?> askName(
  BuildContext context,
  String title, [
  String initial = '',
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
        decoration: const InputDecoration(labelText: 'Nom'),
        onChanged: (text) => name = text,
        onFieldSubmitted: (_) => Navigator.pop(context, true),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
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
          title: const Text('Nouvelle playlist'),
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
    final name = await askName(context, 'Nouvelle playlist');
    id = name == null ? null : await app.playlists.create(name);
  }
  if (id == null) return;
  final added = await app.playlists.add(id, songs.map((s) => s.path));
  _say(messenger, added == 0 ? 'Déjà dans la playlist' : 'Ajouté : $added');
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
        _say(messenger, '$name : aucun titre retrouvé');
        continue;
      }
      await app.playlists.add(await app.playlists.create(name), found);
      _say(messenger, '$name : ${found.length} sur ${lines.length} retrouvés');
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
    final name = await askName(context, 'Nouvelle playlist');
    if (name != null) await widget.app.playlists.create(name);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: lists,
    builder: (context, found) => ListView(
      children: [
        ListTile(
          leading: const Icon(Icons.add),
          title: const Text('Nouvelle playlist'),
          onTap: _create,
        ),
        ListTile(
          leading: const Icon(Icons.file_open),
          title: const Text('Importer un fichier M3U'),
          onTap: () => _import(context, widget.app, widget.songs),
        ),
        const Divider(),
        for (final (list, size) in found.data ?? <(Playlist, int)>[])
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.queue_music)),
            title: Text(list.name),
            subtitle: Text(count(size)),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => PlaylistPage(widget.app, list.id),
              ),
            ),
          ),
      ],
    ),
  );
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
      if (saved != null) _say(messenger, 'Playlist exportée');
    } catch (e) {
      _say(messenger, '$e');
    }
  }

  Future<void> _rename(Playlist playlist) async {
    final name = await askName(context, 'Renommer', playlist.name);
    if (name != null) await widget.app.playlists.rename(widget.id, name);
  }

  Future<void> _delete(Playlist playlist) async {
    final navigator = Navigator.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Supprimer « ${playlist.name} » ?'),
        content: const Text('Les fichiers sont conservés.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Supprimer'),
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
                  tooltip: 'Trier',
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
                      child: const Text('Renommer'),
                    ),
                    PopupMenuItem(
                      value: () => _export(info.name, shown),
                      child: const Text('Exporter en M3U'),
                    ),
                    PopupMenuItem(
                      value: () => _delete(info),
                      child: const Text('Supprimer'),
                    ),
                  ],
                ),
              ],
            ),
            body: shown.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Playlist vide. Ajoutez des titres avec leur menu ⋮.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : SongList(
                    widget.app,
                    shown,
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
