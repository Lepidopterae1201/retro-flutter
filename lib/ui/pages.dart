// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import '../i18n.dart';
import 'package:file_picker/file_picker.dart';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart' hide Action;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/database.dart';
import '../data/grouping.dart';
import '../data/artist_images.dart';
import '../tags/autobackup.dart';
import '../tags/backup.dart';
import '../player/handler.dart';
import '../tags/logic.dart';
import 'common.dart';
import '../player/effects.dart';
import 'cleanup.dart';
import 'equalizer.dart';
import 'filters_page.dart';
import 'navigation.dart';
import 'privacy.dart';
import 'playlists.dart';
import 'selection.dart';
import 'theme.dart';

/// Saves everything but the music in a file chosen by the user.
Future<void> saveBackup(BuildContext context, App app) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String text) =>
      messenger.showSnackBar(SnackBar(content: Text(text)));
  try {
    final bytes = await backupOf(app);
    final day = DateTime.now().toIso8601String().substring(0, 10);
    final saved = await FilePicker.saveFile(
      fileName: 'phalene-music-$day.rmbak',
      bytes: Uint8List.fromList(bytes),
    );
    if (saved != null) say(tr('Sauvegarde enregistrée'));
  } catch (e) {
    say('$e');
  }
}

/// Merges a backup of this application or of the Android one.
Future<void> importAndroidBackup(BuildContext context, App app) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String text) => messenger.showSnackBar(
    SnackBar(content: Text(text), duration: const Duration(seconds: 12)),
  );
  try {
    final picked = await FilePicker.pickFiles();
    if (picked.isEmpty) return;
    // Files are matched against the library: it must be up to date.
    await app.library.rescan();
    final result = await importBackup(
      await picked.first.readAsBytes(),
      songs: await app.library.watchSongs().first,
      annotations: app.annotations,
      playlists: app.playlists,
      artists: app.artists,
      images: app.images,
      lyrics: app.lyrics,
      favourites: app.favourites,
      spoken: app.spoken,
      preferences: await SharedPreferences.getInstance(),
    );
    say(
      tr(
        'Ajouté : {0} tag(s), {1} commentaire(s), {2} marqueur(s), {3} écoute(s), {4} playlist(s), {5} image(s) d’artistes, {6} parole(s), {7} radio(s), {8} position(s) de lecture. Fichiers introuvables : {9}.{10}',
        [
          result.tags,
          result.comments,
          result.markers,
          result.listens,
          result.playlists,
          result.images,
          result.lyrics,
          result.stations,
          result.positions,
          result.missing.length,
          result.settings > 0
              ? ' Redémarre l’application pour retrouver les réglages.'
              : '',
        ],
      ),
    );
  } catch (e) {
    say(tr('Sauvegarde illisible : {0}', [e]));
  }
}

/// Copies chosen files into the application and reads them.
Future<void> importFiles(BuildContext context, App app) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final picked = await FilePicker.pickFiles(type: FileType.audio);
    for (final file in picked) {
      final path = file.path;
      if (path != null) {
        await File(path).copy(app.library.place(file.name).path);
      }
    }
    if (picked.isNotEmpty) await app.library.rescan();
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('$e')));
  }
}

class SongsPage extends StatelessWidget {
  const SongsPage(this.app, this.songs, {super.key});

  final App app;
  final List<Song> songs;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: app.library.rescan,
    child: songs.isEmpty
        ? ListView(
            children: [
              const SizedBox(height: 120),
              Center(child: Text(tr('Aucun titre pour l’instant.'))),
              Center(
                child: TextButton.icon(
                  onPressed: () => importFiles(context, app),
                  icon: const Icon(Icons.add),
                  label: Text(tr('Importer des fichiers')),
                ),
              ),
            ],
          )
        : SongList(app, songs),
  );
}

/// The songs marked with the heart.
/// Albums as a grid of covers, artists and folders as a list.
class GroupsPage extends StatelessWidget {
  const GroupsPage(
    this.app,
    this.groups, {
    super.key,
    required this.icon,
    this.grid = false,
  });

  final App app;
  final List<Group> groups;
  final IconData icon;
  final bool grid;

  void _open(BuildContext context, Group group) => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => GroupPage(app, group)),
  );

  /// The picture chosen for an artist, the icon of the page otherwise.
  Widget _avatar(Group group) {
    if (icon == Icons.person) app.images.want(group.title);
    final file = icon == Icons.person ? app.images.of(group.title) : null;
    return CircleAvatar(
      backgroundImage: file == null
          ? null
          : ResizeImage(FileImage(file), width: 160),
      child: file == null ? Icon(icon) : null,
    );
  }

  List<Action<String>> _actions(BuildContext context) {
    List<Group> of(List<String> chosen) {
      final byKey = {for (final g in groups) g.key: g};
      return [for (final key in chosen) ?byKey[key]];
    }

    void folders(List<String> chosen, void Function(String) to) {
      for (final path in chosen) {
        to(path);
      }
    }

    return [
      ...songActions<String>(
        context,
        app,
        // Once each, even when shared by two artists.
        (chosen) => {for (final g in of(chosen)) ...g.songs}.toList(),
      ),
      if (icon == Icons.folder) ...[
        Action(
          tr('Exclure (liste noire)'),
          (chosen) => folders(chosen, app.filters.exclude),
        ),
        Action(
          tr('Ajouter à la liste blanche'),
          (chosen) => folders(chosen, app.filters.allow),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (groups.isEmpty) {
      return Center(child: Text(tr('Rien à afficher.')));
    }
    final keys = [for (final g in groups) g.key];
    return Selectable<String>(
      items: keys,
      actions: _actions(context),
      builder: (context, chosen, toggle) {
        VoidCallback tap(int i) => chosen.isEmpty
            ? () => _open(context, groups[i])
            : () => toggle(keys[i]);
        if (!grid) {
          return ListView.builder(
            itemCount: groups.length,
            itemBuilder: (context, i) => ListTile(
              selected: chosen.contains(keys[i]),
              leading: chosen.contains(keys[i])
                  ? const CircleAvatar(child: Icon(Icons.check))
                  : _avatar(groups[i]),
              title: Text(groups[i].title),
              subtitle: Text(groups[i].subtitle),
              trailing: chosen.isNotEmpty
                  ? null
                  : icon == Icons.folder
                  ? FolderMenu(app, groups[i])
                  : icon == Icons.person
                  ? ImageMenu(app, groups[i].title)
                  : null,
              onTap: tap(i),
              onLongPress: () => toggle(keys[i]),
            ),
          );
        }
        return LayoutBuilder(
          builder: (context, box) {
            final columns = (box.maxWidth / 180).floor().clamp(2, 8);
            final width = (box.maxWidth - 12 * (columns + 1)) / columns;
            return GridView.builder(
              padding: const EdgeInsets.all(12),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                mainAxisExtent:
                    width + MediaQuery.textScalerOf(context).scale(44),
              ),
              itemCount: groups.length,
              itemBuilder: (context, i) => Semantics(
                selected: chosen.contains(keys[i]),
                button: true,
                child: InkWell(
                  onTap: tap(i),
                  onLongPress: () => toggle(keys[i]),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Stack(
                        children: [
                          Cover(groups[i].songs.first.path, size: width),
                          if (chosen.contains(keys[i]))
                            Positioned.fill(
                              child: ColoredBox(
                                color: Colors.black54,
                                child: Icon(
                                  Icons.check_circle,
                                  size: width / 3,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                        ],
                      ),
                      Text(
                        groups[i].title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(
                        groups[i].subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Chooses or removes the picture of an artist.
class ImageMenu extends StatelessWidget {
  const ImageMenu(this.app, this.artist, {super.key});

  final App app;
  final String artist;

  Future<void> _choose(ScaffoldMessengerState messenger) async {
    try {
      final picked = await FilePicker.pickFiles(type: FileType.image);
      if (picked.isEmpty) return;
      await app.images.set(artist, await picked.first.readAsBytes());
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
    onSelected: (action) => action(),
    itemBuilder: (_) => [
      PopupMenuItem(
        value: () => _choose(ScaffoldMessenger.of(context)),
        child: Text(tr('Choisir une image')),
      ),
      if (app.images.of(artist) != null)
        PopupMenuItem(
          value: () => app.images.remove(artist),
          child: Text(tr('Retirer l’image')),
        ),
    ],
  );
}

/// Puts a folder in one of the two lists.
class FolderMenu extends StatelessWidget {
  const FolderMenu(this.app, this.group, {super.key});

  final App app;
  final Group group;

  @override
  Widget build(BuildContext context) {
    final folder = p.dirname(group.songs.first.path);
    return PopupMenuButton<void Function(String)>(
      onSelected: (action) => action(folder),
      itemBuilder: (context) => [
        PopupMenuItem(
          value: app.filters.exclude,
          child: Text(tr('Exclure (liste noire)')),
        ),
        PopupMenuItem(
          value: app.filters.allow,
          child: Text(tr('Ajouter à la liste blanche')),
        ),
        PopupMenuItem(
          value: app.spoken.toggleFolder,
          child: MarkedLabel(
            tr('Livres audio / podcasts'),
            marked: app.spoken.isFolder(folder),
          ),
        ),
      ],
    );
  }
}

class GroupPage extends StatelessWidget {
  const GroupPage(this.app, this.group, {super.key});

  final App app;
  final Group group;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(group.title),
      actions: [
        Builder(
          builder: (context) => IconButton(
            tooltip: tr('Tout ajouter à une playlist'),
            icon: const Icon(Icons.playlist_add),
            onPressed: () => addToPlaylist(context, app, group.songs),
          ),
        ),
      ],
    ),
    body: ListenableBuilder(
      listenable: app.filters,
      builder: (context, _) => SongList(app, app.filters.apply(group.songs)),
    ),
  );
}

class SearchPage extends StatefulWidget {
  const SearchPage(this.app, this.songs, {super.key});

  final App app;
  final List<Song> songs;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final field = TextEditingController();

  /// Songs whose tags or comments match.
  Set<String> annotated = {};

  /// Markers whose name matches, with their file as a full path.
  List<Marker> markers = [];

  Future<void> _changed(String query) async {
    setState(() {
      annotated = {};
      markers = [];
    });
    final found = await widget.app.annotations.matching(query);
    final marked = await widget.app.annotations.markersMatching(query);
    if (mounted && field.text == query) {
      setState(() {
        annotated = found;
        markers = marked;
      });
    }
  }

  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  void _remember() => widget.app.history.add(field.text);

  /// Recent searches, offered while the field is empty.
  Widget _history() {
    final history = widget.app.history;
    final past = history.all;
    return ListView(
      children: [
        for (final query in past)
          ListTile(
            leading: const Icon(Icons.history),
            title: Text(query),
            trailing: IconButton(
              tooltip: tr('Oublier'),
              icon: const Icon(Icons.close),
              onPressed: () => setState(() => history.remove(query)),
            ),
            onTap: () {
              field.text = query;
              _changed(query);
            },
          ),
        if (past.isNotEmpty)
          TextButton(
            onPressed: () => setState(history.clear),
            child: Text(tr('Effacer l’historique')),
          ),
      ],
    );
  }

  /// Markers found, each one playing its song from there.
  List<Widget> _markerRows() {
    final byPath = {for (final s in widget.songs) s.path: s};
    return [
      for (final m in markers.take(5))
        if (byPath[m.path] case final song?)
          ListTile(
            dense: true,
            leading: const Icon(Icons.bookmark),
            title: Text(m.label),
            subtitle: Text(
              '${formatMarker(m.position)} · ${song.title} · ${artistOf(song)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () {
              _remember();
              widget.app.handler.playAt(
                itemOf(song),
                Duration(milliseconds: m.position),
              );
            },
          ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final found = search(widget.songs, field.text, annotated);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SearchBar(
            controller: field,
            hintText: tr('Titre, artiste, tag, commentaire, marqueur'),
            leading: const Icon(Icons.search),
            trailing: [
              if (field.text.isNotEmpty)
                IconButton(
                  tooltip: tr('Effacer'),
                  onPressed: () => setState(field.clear),
                  icon: const Icon(Icons.close),
                ),
            ],
            onChanged: _changed,
            onSubmitted: (_) => _remember(),
          ),
        ),
        if (field.text.isNotEmpty) ..._markerRows(),
        Expanded(
          child: field.text.isEmpty
              ? _history()
              : found.isEmpty && markers.isEmpty
              ? Center(child: Text(tr('Aucun résultat')))
              : SongList(widget.app, found, onPlay: _remember),
        ),
      ],
    );
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage(this.app, {super.key});

  final App app;
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        app.navigation,
        app.theme,
        app.theme.mode,
        app.artists,
        app.images,
      ]),
      builder: (context, _) => ListView(
        children: [
          _heading(context, tr('Lecture')),
          ListTile(
            title: Text(tr('Fondu enchaîné')),
            subtitle: Text(tr('Les titres se mélangent à la fin de chacun.')),
          ),
          ValueListenableBuilder<int>(
            valueListenable: app.handler.crossfade,
            builder: (context, seconds, _) => Column(
              children: [
                SwitchListTile(
                  title: Text(tr('Activer le fondu')),
                  value: seconds > 0,
                  onChanged: (on) => app.handler.setCrossfade(
                    on ? app.handler.crossfadeLast : 0,
                  ),
                ),
                if (seconds > 0)
                  ListTile(
                    title: Text(tr('Durée : {0} s', [seconds])),
                    subtitle: Slider(
                      value: seconds.toDouble(),
                      min: 1,
                      max: 20,
                      divisions: 19,
                      label: '$seconds s',
                      onChanged: (v) => app.handler.setCrossfade(v.round()),
                    ),
                  ),
              ],
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: app.handler.silenceEnd,
            builder: (context, on, _) => SwitchListTile(
              title: Text(tr('Ignorer les silences de fin')),
              subtitle: Text(
                tr(
                  'Le titre suivant arrive dès le dernier son, avec ou sans fondu.',
                ),
              ),
              value: on,
              onChanged: (v) => app.handler.setSilence(end: v),
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: app.handler.silenceStart,
            builder: (context, on, _) => SwitchListTile(
              title: Text(tr('Ignorer les silences de début')),
              subtitle: Text(tr('Le titre démarre à son premier son.')),
              value: on,
              onChanged: (v) => app.handler.setSilence(start: v),
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: app.handler.silenceCareful,
            builder: (context, careful, _) => ListenableBuilder(
              listenable: Listenable.merge([
                app.handler.silenceEnd,
                app.handler.silenceStart,
              ]),
              builder: (context, _) =>
                  app.handler.silenceEnd.value || app.handler.silenceStart.value
                  ? Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: SegmentedButton<bool>(
                        segments: [
                          ButtonSegment(
                            value: false,
                            label: Text(tr('Sensibilité normale')),
                          ),
                          ButtonSegment(
                            value: true,
                            label: Text(tr('Prudente')),
                          ),
                        ],
                        selected: {careful},
                        onSelectionChanged: (s) =>
                            app.handler.setSilence(careful: s.single),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: app.handler.normalize,
            builder: (context, on, _) => SwitchListTile(
              title: Text(tr('Normaliser le volume')),
              subtitle: Text(
                tr('Baisse les titres trop forts, sans toucher aux plus doux.'),
              ),
              value: on,
              onChanged: (v) => app.handler.setSilence(level: v),
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: app.handler.resumeOnDevice,
            builder: (context, on, _) => SwitchListTile(
              title: Text(tr('Reprendre à la connexion')),
              subtitle: Text(
                tr(
                  'Lance la musique quand un casque ou la voiture se connecte.',
                ),
              ),
              value: on,
              onChanged: app.handler.setResumeOnDevice,
            ),
          ),
          if (Effects.supported)
            ListTile(
              leading: const Icon(Icons.equalizer),
              title: Text(tr('Égaliseur')),
              subtitle: Text(tr('Réglage des fréquences et volume en plus')),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => EqualizerPage(app)),
              ),
            ),
          _heading(context, tr('Bibliothèque')),
          ListTile(
            leading: const Icon(Icons.add),
            title: Text(tr('Importer des fichiers')),
            onTap: () => importFiles(context, app),
          ),
          ListTile(
            leading: const Icon(Icons.refresh),
            title: Text(tr('Actualiser la bibliothèque')),
            onTap: app.library.rescan,
          ),
          ListTile(
            leading: const Icon(Icons.cleaning_services),
            title: Text(tr('Doublons et nettoyage')),
            subtitle: Text(tr('Copies, pochettes et tags manquants')),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => CleanupPage(app)),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.group),
            title: Text(tr('Séparateurs d’artistes')),
            subtitle: Text(
              app.artists.separators.isEmpty
                  ? tr('Aucun')
                  : app.artists.separators,
            ),
            onTap: () async {
              final typed = await askName(
                context,
                tr('Séparateurs d’artistes'),
                app.artists.separators,
                tr('Séparés par des espaces'),
              );
              if (typed != null) app.artists.general(typed);
            },
          ),
          ListTile(
            leading: const Icon(Icons.visibility_off),
            title: Text(tr('Titres exclus')),
            subtitle: Text(tr('Listes noire et blanche, durée minimale')),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => FiltersPage(app)),
            ),
          ),
          ListTile(
            title: Text(tr('Télécharger les images d’artistes')),
            subtitle: Text(tr('Les noms des artistes sont envoyés à Deezer.')),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<Download>(
              segments: [
                for (final d in Download.values)
                  ButtonSegment(value: d, label: Text(d.label)),
              ],
              selected: {app.images.download},
              onSelectionChanged: (s) => app.images.allow(s.single),
            ),
          ),
          _heading(context, tr('Apparence')),
          ListTile(title: Text(tr('Langue'))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<String>(
              segments: [
                ButtonSegment(value: '', label: Text(tr('Système'))),
                const ButtonSegment(value: 'fr', label: Text('Français')),
                const ButtonSegment(value: 'en', label: Text('English')),
              ],
              selected: {chosenLanguage ?? ''},
              onSelectionChanged: (s) async {
                final code = s.single.isEmpty ? null : s.single;
                final preferences = await SharedPreferences.getInstance();
                code == null
                    ? await preferences.remove(languageKey)
                    : await preferences.setString(languageKey, code);
                chooseLanguage(code);
              },
            ),
          ),
          ListTile(title: Text(tr('Thème'))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<ThemeMode>(
              segments: [
                ButtonSegment(
                  value: ThemeMode.system,
                  label: Text(tr('Système')),
                ),
                ButtonSegment(value: ThemeMode.light, label: Text(tr('Clair'))),
                ButtonSegment(value: ThemeMode.dark, label: Text(tr('Sombre'))),
              ],
              selected: {app.theme.mode.value},
              onSelectionChanged: (s) => app.theme.chooseMode(s.single),
            ),
          ),
          ListTile(title: Text(tr('Couleur d’accent'))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, color) in Accent.choices.indexed)
                  IconButton.filled(
                    tooltip: tr(Accent.names[i]),
                    isSelected: app.theme.value == color,
                    style: IconButton.styleFrom(
                      backgroundColor: color,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => app.theme.choose(color),
                    icon: Icon(
                      app.theme.value == color ? Icons.check : Icons.circle,
                      color: app.theme.value == color ? null : color,
                    ),
                  ),
              ],
            ),
          ),
          ListTile(
            title: Text(tr('Barre du bas')),
            subtitle: Text(tr('Maintenir la poignée pour changer l’ordre.')),
          ),
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorder: (from, to) =>
                app.navigation.move(from, to > from ? to - 1 : to),
            children: [
              for (final (i, d) in app.navigation.order.indexed)
                SwitchListTile(
                  key: ValueKey(d),
                  secondary: ReorderableDragStartListener(
                    index: i,
                    child: const Icon(Icons.drag_handle),
                  ),
                  title: Text(d.label),
                  value: app.navigation.visible.contains(d),
                  onChanged: d == Destination.settings
                      ? null
                      : (_) => app.navigation.toggle(d),
                ),
            ],
          ),
          _heading(context, tr('Données')),
          ListTile(
            leading: const Icon(Icons.save),
            title: Text(tr('Sauvegarder')),
            subtitle: Text(tr('Tout sauf la musique, dans un fichier')),
            onTap: () => saveBackup(context, app),
          ),
          ListenableBuilder(
            listenable: app.autoBackup,
            builder: (context, _) => Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.backup),
                  title: Text(tr('Sauvegarde automatique')),
                  subtitle: Text(
                    app.autoBackup.error != null
                        ? tr('Échec : {0}', [app.autoBackup.error])
                        : app.autoBackup.last == null
                        ? tr('Une fois par semaine, à l’ouverture de l’app.')
                        : tr('Dernière : {0}', [
                            app.autoBackup.last!.toIso8601String().substring(
                              0,
                              10,
                            ),
                          ]),
                  ),
                  value: app.autoBackup.enabled,
                  onChanged: (on) async {
                    await app.autoBackup.setEnabled(on);
                    if (on) await app.autoBackup.run(app);
                  },
                ),
                if (app.autoBackup.enabled)
                  ListTile(
                    title: Text(tr('Dossier des sauvegardes')),
                    subtitle: Text(app.autoBackup.place(app)),
                    trailing: app.autoBackup.folder == null
                        ? null
                        : IconButton(
                            tooltip: tr('Dossier par défaut'),
                            icon: const Icon(Icons.restart_alt),
                            onPressed: () => app.autoBackup.setFolder(null),
                          ),
                    onTap: () async {
                      // ignore: deprecated_member_use
                      final chosen = await FilePicker.getDirectoryPath();
                      if (chosen != null) {
                        await app.autoBackup.setFolder(chosen);
                      }
                    },
                  ),
              ],
            ),
          ),
          ListTile(
            leading: const Icon(Icons.restore),
            title: Text(tr('Importer une sauvegarde')),
            subtitle: Text(tr('De cette application ou de la version Android')),
            onTap: () => importAndroidBackup(context, app),
          ),
          _heading(context, tr('À propos')),
          ListTile(
            leading: const Icon(Icons.privacy_tip),
            title: Text(tr('Confidentialité')),
            subtitle: Text(tr('Ce qui quitte le téléphone, et quand')),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const PrivacyPage()),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.gavel),
            title: Text(tr('Licences')),
            subtitle: Text(tr('GPL v3 et logiciels libres utilisés')),
            onTap: () => showLicensePage(
              context: context,
              applicationName: 'Phalène Music',
              applicationVersion: '1.2.1',
              applicationLegalese:
                  'Copyright (C) 2026 Lepidopterae1201\nGPL v3',
            ),
          ),
        ],
      ),
    );
  }
}

/// A title above a group of settings.
Widget _heading(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
  child: Text(
    text,
    style: Theme.of(context).textTheme.titleSmall?.copyWith(
      color: Theme.of(context).colorScheme.primary,
    ),
  ),
);
