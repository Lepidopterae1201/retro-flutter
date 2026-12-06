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
import '../ui/common.dart';
import 'logic.dart';
import 'history.dart';
import 'insights.dart';
import 'recap.dart';
import 'ui.dart';

enum _Period {
  week('Semaine', 7),
  month('Mois', 30),
  year('Année', 365),
  all('Tout', 0);

  const _Period(this._label, this.days);

  final String _label;
  String get label => tr(_label);
  final int days;
}

const _months = [
  'janv.',
  'févr.',
  'mars',
  'avr.',
  'mai',
  'juin',
  'juil.',
  'août',
  'sept.',
  'oct.',
  'nov.',
  'déc.',
];

/// What was listened to, over a period.
class StatisticsPage extends StatefulWidget {
  const StatisticsPage(this.app, this.songs, {super.key});

  final App app;
  final List<Song> songs;

  @override
  State<StatisticsPage> createState() => _StatisticsPageState();
}

class _StatisticsPageState extends State<StatisticsPage> {
  late final listens = widget.app.annotations.watchListens();
  _Period period = _Period.month;
  DateTimeRange? range;

  Future<void> _pick() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
      initialDateRange: range,
    );
    if (picked != null) setState(() => range = picked);
  }

  List<Widget> _ranking(String title, List<(String, int)> rows) => [
    ListTile(
      title: Text(title, style: Theme.of(context).textTheme.titleMedium),
    ),
    for (final (i, (name, n)) in rows.indexed)
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${i + 1}. $name',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text('$n'),
              ],
            ),
            LinearProgressIndicator(value: n / rows.first.$2),
          ],
        ),
      ),
  ];

  Widget _timeline(List<(DateTime, int)> slots, bool byMonth) {
    final most = slots.fold(1, (m, s) => s.$2 > m ? s.$2 : m);
    final color = Theme.of(context).colorScheme.primary;
    final small = Theme.of(context).textTheme.labelSmall;
    return SizedBox(
      height: 180,
      // Starts at the most recent.
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        reverse: true,
        itemCount: slots.length,
        itemBuilder: (context, i) {
          final (day, n) = slots[slots.length - 1 - i];
          return SizedBox(
            width: 44,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (n > 0) Text('$n', style: small),
                Container(width: 20, height: 120 * n / most, color: color),
                Text(
                  byMonth
                      ? tr(_months[day.month - 1])
                      : '${day.day}/${day.month}',
                  style: small,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Listens by hour of the day, as bars.
  List<Widget> _hours(List<int> hours) {
    final most = hours.fold(1, (m, n) => n > m ? n : m);
    final color = Theme.of(context).colorScheme.primary;
    return [
      ListTile(
        title: Text(
          tr('À quelle heure'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: SizedBox(
          height: 80,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final (h, n) in hours.indexed)
                Expanded(
                  child: Tooltip(
                    message: '$h h : $n',
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      height: 2 + 76 * n / most,
                      color: color,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final h in [0, 6, 12, 18, 23])
              Text('$h h', style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
      ),
    ];
  }

  Widget _content(List<Listen> all) {
    final now = DateTime.now();
    DateTime at(Listen l) => DateTime.fromMillisecondsSinceEpoch(l.playedAt);
    final since = period == _Period.all
        ? null
        : now.subtract(Duration(days: period.days));
    final picked = range;
    // The day after the last one picked, at midnight.
    final end = picked == null
        ? null
        : DateTime(picked.end.year, picked.end.month, picked.end.day + 1);
    final shown = all.where((l) {
      final t = at(l);
      if (picked != null) {
        return !t.isBefore(picked.start) && t.isBefore(end!);
      }
      return since == null || !t.isBefore(since);
    }).toList();

    final chips = Padding(
      padding: const EdgeInsets.all(12),
      child: Wrap(
        spacing: 8,
        children: [
          for (final p in _Period.values)
            ChoiceChip(
              label: Text(p.label),
              selected: picked == null && p == period,
              onSelected: (_) => setState(() {
                period = p;
                range = null;
              }),
            ),
          ChoiceChip(
            label: Text(tr('Dates…')),
            selected: picked != null,
            onSelected: (_) => _pick(),
          ),
        ],
      ),
    );
    final recaps = [
      ListTile(
        leading: const Icon(Icons.history),
        title: Text(tr('Historique')),
        subtitle: Text(tr('Toutes les écoutes, jour par jour')),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => HistoryPage(widget.app, widget.songs),
          ),
        ),
      ),
      for (final y in ({
        for (final l in all) at(l).year,
      }.toList()..sort()).reversed)
        if (enoughFor(all, y) && (y < now.year || recapYear(now) == y))
          ListTile(
            leading: const Icon(Icons.auto_awesome),
            title: Text(tr('Récap {0}', [y])),
            subtitle: Text(tr('Ton année en musique')),
            onTap: () => openRecap(
              Navigator.of(context),
              ScaffoldMessenger.of(context),
              widget.app,
              y,
            ),
          ),
    ];
    if (shown.isEmpty) {
      return ListView(
        children: [
          chips,
          ...recaps,
          Center(child: Text(tr('Aucune écoute sur cette période.'))),
        ],
      );
    }

    // Newest first, so the oldest is last.
    var from = picked?.start ?? since ?? at(shown.last);
    final to = end == null || end.isAfter(now)
        ? now
        : end.subtract(const Duration(seconds: 1));
    if (from.isAfter(to)) from = to;
    final byMonth = to.difference(from).inDays > 62;
    final streak = streaks(all.map(at), now);
    final earlier = onThisDay(all, now);
    // Against the period just before, of the same length.
    final before = picked != null || since == null
        ? null
        : change(
            shown.length,
            all.where((l) {
              final t = at(l);
              return !t.isBefore(since.subtract(Duration(days: period.days))) &&
                  t.isBefore(since);
            }).length,
          );
    final split = widget.app.artists.splitter();
    final genres = {for (final s in widget.songs) s.path: s.genre};
    // An estimate: each counted listen is taken as the whole song.
    final heard = Duration(
      milliseconds: shown.fold(0, (sum, l) => sum + l.durationMs),
    );

    return ListView(
      children: [
        chips,
        ...recaps,
        ListTile(
          title: Text(tr('{0} écoute(s)', [shown.length])),
          subtitle: Text(
            [
              tr('Environ {0}', [time(heard)]),
              if (before != null)
                tr('{0} % par rapport à avant', [
                  before > 0 ? '+$before' : '$before',
                ]),
            ].join(' · '),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.local_fire_department),
          title: Text(tr('Série en cours : {0} jour(s)', [streak.current])),
          subtitle: Text(tr('Record : {0} jour(s)', [streak.best])),
        ),
        _timeline(timeline(shown.map(at), from, to, byMonth: byMonth), byMonth),
        ..._hours(byHour(shown.map(at))),
        if (earlier.isNotEmpty) ...[
          ListTile(
            title: Text(
              tr('Il y a un an ou plus, ce jour-là'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          for (final l in earlier.take(5))
            ListTile(
              dense: true,
              title: Text('${l.title} · ${l.artist}'),
              subtitle: Text('${at(l).year}'),
            ),
        ],
        ..._ranking(
          tr('Titres'),
          top(shown.map((l) => '${l.title} · ${l.artist}')),
        ),
        ..._ranking(
          tr('Artistes'),
          top(shown.expand((l) => split(l.artist, l.title))),
        ),
        ..._ranking(
          tr('Genres'),
          top(
            shown.map((l) {
              final genre = genres[widget.app.annotations.path(l.path)];
              return genre == null || genre.isEmpty
                  ? tr('Genre inconnu')
                  : genre;
            }),
          ),
        ),
        ListTile(
          title: Text(
            tr('Dernières écoutes'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        for (final l in shown.take(20))
          ListTile(
            dense: true,
            title: Text('${l.title} · ${l.artist}'),
            subtitle: Text(date(l.playedAt)),
          ),
        TextButton(
          onPressed: () async {
            if (await confirm(
              context,
              tr('Effacer les statistiques ?'),
              tr('Toutes les écoutes seront oubliées.'),
            )) {
              await widget.app.annotations.clearListens();
            }
          },
          child: Text(tr('Effacer les statistiques')),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: listens,
    builder: (context, found) => found.data == null
        ? const Center(child: CircularProgressIndicator())
        : _content(found.data!),
  );
}
