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
import '../player/handler.dart';
import '../ui/common.dart';
import 'recap.dart';

/// Everything that was listened to, day by day.
class HistoryPage extends StatelessWidget {
  const HistoryPage(this.app, this.songs, {super.key});

  final App app;

  /// Every song of the library, to play what is chosen.
  final List<Song> songs;

  String _heading(DateTime day, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final gap = today.difference(day).inDays;
    if (gap == 0) return tr('Aujourd’hui');
    if (gap == 1) return tr('Hier');
    return '${day.day} ${monthName(day.month)}${day.year == now.year ? '' : ' ${day.year}'}';
  }

  String _clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final byPath = {for (final s in songs) s.path: s};
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: Text(tr('Historique'))),
      body: StreamBuilder<List<Listen>>(
        stream: app.annotations.watchListens(),
        builder: (context, found) {
          final listens = found.data;
          if (listens == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (listens.isEmpty) {
            return Center(child: Text(tr('Aucune écoute pour l’instant.')));
          }
          // Titles of days and listens in one list, newest first.
          final rows = <Object>[];
          DateTime? day;
          for (final l in listens) {
            final t = DateTime.fromMillisecondsSinceEpoch(l.playedAt);
            final d = DateTime(t.year, t.month, t.day);
            if (d != day) {
              day = d;
              rows.add(d);
            }
            rows.add(l);
          }
          return ListView.builder(
            itemCount: rows.length,
            itemBuilder: (context, i) {
              final row = rows[i];
              if (row is DateTime) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                  child: Text(
                    _heading(row, now),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                );
              }
              final l = row as Listen;
              final song = byPath[app.annotations.path(l.path)];
              return ListTile(
                dense: true,
                title: Text(
                  l.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${l.artist} · ${_clock(DateTime.fromMillisecondsSinceEpoch(l.playedAt))}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: song == null
                    ? null
                    : () => app.handler.playAll([itemOf(song)]),
              );
            },
          );
        },
      ),
    );
  }
}
