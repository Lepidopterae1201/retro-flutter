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

import '../data/database.dart';
import '../data/grouping.dart';
import '../player/handler.dart';
import '../ui/common.dart';

/// Audiobooks and podcasts, each with where it was left.
class SpokenPage extends StatelessWidget {
  const SpokenPage(this.app, this.songs, {super.key});

  final App app;
  final List<Song> songs;

  @override
  Widget build(BuildContext context) {
    if (songs.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            tr(
              'Les fichiers des dossiers Audiobooks et Podcasts apparaissent ici. Pour en ajouter d’autres, utilisez le menu ⋮ d’un titre ou d’un dossier.',
            ),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    // The positions move while listening.
    return StreamBuilder(
      stream: app.handler.playbackState,
      builder: (context, _) => ListView.builder(
        itemCount: songs.length,
        itemBuilder: (context, i) {
          final song = songs[i];
          final length = time(Duration(milliseconds: song.durationMs));
          final spot = app.spoken.position(song.path);
          return ListTile(
            leading: Cover(song.path),
            title: Text(
              song.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              '${artistOf(song)} · '
              '${spot > Duration.zero ? tr('reprise à {0} sur ', [time(spot)]) : ''}'
              '$length',
            ),
            trailing: SongMenu(app, song),
            onTap: () =>
                app.handler.playAll(songs.map(itemOf).toList(), index: i),
          );
        },
      ),
    );
  }
}
