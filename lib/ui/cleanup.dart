// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import '../i18n.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../data/cleanup.dart';
import '../data/covers.dart';
import '../data/database.dart';
import '../data/grouping.dart';
import '../edit/ui.dart';
import 'common.dart';

/// Duplicates, songs without picture, songs with missing tags.
class CleanupPage extends StatelessWidget {
  const CleanupPage(this.app, {super.key});

  final App app;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Scaffold(
      appBar: AppBar(
        title: Text(tr('Doublons et nettoyage')),
        bottom: TabBar(
          tabs: [
            Tab(text: tr('Doublons')),
            Tab(text: tr('Sans pochette')),
            Tab(text: tr('Tags manquants')),
          ],
        ),
      ),
      body: StreamBuilder<List<Song>>(
        stream: app.library.watchSongs(),
        builder: (context, found) {
          final songs = [
            for (final s in found.data ?? <Song>[])
              if (!app.spoken.isSpoken(s.path)) s,
          ];
          if (found.data == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return TabBarView(
            children: [
              _Duplicates(app, songs),
              _NoCover(app, songs),
              _Missing(app, songs),
            ],
          );
        },
      ),
    ),
  );
}

class _Duplicates extends StatelessWidget {
  const _Duplicates(this.app, this.songs);

  final App app;
  final List<Song> songs;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app.filters,
    builder: (context, _) {
      // A copy already hidden is no longer a problem.
      final groups = duplicates(app.filters.apply(songs));
      if (groups.isEmpty) {
        return Center(child: Text(tr('Aucun doublon trouvé.')));
      }
      return ListView(
        children: [
          for (final group in groups)
            Card(
              margin: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ListTile(
                    title: Text(group.first.title),
                    subtitle: Text(artistOf(group.first)),
                  ),
                  for (final song in group)
                    ListTile(
                      dense: true,
                      title: Text(
                        p.dirname(song.path),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${p.basename(song.path)} · '
                        '${time(Duration(milliseconds: song.durationMs))} · '
                        '${(song.size / 1048576).toStringAsFixed(1)} Mo',
                      ),
                      trailing: TextButton(
                        onPressed: () {
                          // Hidden, not deleted: it can be shown again.
                          for (final other in group) {
                            if (other != song) app.filters.hide(other.path);
                          }
                        },
                        child: Text(tr('Garder celui-ci')),
                      ),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              tr(
                'Les autres copies sont masquées de la bibliothèque, pas supprimées.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      );
    },
  );
}

class _NoCover extends StatefulWidget {
  const _NoCover(this.app, this.songs);

  final App app;
  final List<Song> songs;

  @override
  State<_NoCover> createState() => _NoCoverState();
}

class _NoCoverState extends State<_NoCover> {
  final bare = <Song>[];
  int checked = 0;
  bool running = false, done = false;

  /// Reads each file one after the other: it is slow on a big library.
  Future<void> _scan() async {
    setState(() {
      running = true;
      bare.clear();
      checked = 0;
    });
    for (final song in widget.songs) {
      if (!mounted) return;
      if (await Covers.of(song.path) == null) bare.add(song);
      checked++;
      if (checked % 10 == 0) setState(() {});
    }
    if (mounted) {
      setState(() {
        running = false;
        done = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListTile(
        title: Text(
          running
              ? tr('{0} sur {1} vérifiés', [checked, widget.songs.length])
              : done
              ? tr('{0} titre(s) sans pochette', [bare.length])
              : tr('Cherche les titres qui n’ont pas de pochette intégrée.'),
        ),
        trailing: FilledButton(
          onPressed: running ? null : _scan,
          child: Text(done ? tr('Relancer') : tr('Chercher')),
        ),
      ),
      if (running)
        LinearProgressIndicator(value: checked / widget.songs.length),
      Expanded(
        child: ListView(
          children: [
            for (final song in bare)
              ListTile(
                leading: Cover(song.path),
                title: Text(song.title),
                subtitle: Text(artistOf(song)),
                onTap: () => editTags(context, widget.app, [song]),
              ),
          ],
        ),
      ),
    ],
  );
}

class _Missing extends StatelessWidget {
  const _Missing(this.app, this.songs);

  final App app;
  final List<Song> songs;

  String _name(String field) => switch (field) {
    'artist' => tr('Artiste'),
    'album' => tr('Album'),
    'genre' => tr('Genre'),
    _ => tr('Année'),
  };

  @override
  Widget build(BuildContext context) {
    final lacking = [
      for (final s in songs)
        if (missingTags(s).isNotEmpty) s,
    ];
    if (lacking.isEmpty) {
      return Center(child: Text(tr('Tous les titres ont leurs tags.')));
    }
    return ListView(
      children: [
        ListTile(
          title: Text(tr('{0} titre(s) incomplets', [lacking.length])),
          subtitle: Text(
            tr(
              'Touche un titre pour le compléter, à la main ou avec MusicBrainz.',
            ),
          ),
        ),
        for (final song in lacking)
          ListTile(
            leading: Cover(song.path),
            title: Text(song.title),
            subtitle: Text(
              tr('Manque : {0}', [missingTags(song).map(_name).join(', ')]),
            ),
            onTap: () => editTags(context, app, [song]),
          ),
      ],
    );
  }
}
