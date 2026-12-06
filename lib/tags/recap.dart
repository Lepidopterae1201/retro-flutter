// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import '../i18n.dart';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/database.dart';
import '../ui/common.dart';
import 'logic.dart';

/// What a year of listening comes to.
class Recap {
  Recap({
    required this.year,
    required this.listens,
    required this.heard,
    required this.songs,
    required this.artists,
    required this.genres,
    required this.distinctSongs,
    required this.distinctArtists,
    required this.bestMonth,
    required this.bestDay,
  });

  final int year;
  final int listens;

  /// An estimate: each counted listen is taken as the whole song.
  final Duration heard;
  final List<(String, int)> songs, artists, genres;
  final int distinctSongs, distinctArtists;

  /// Month number (1 to 12) and its listens.
  final (int, int) bestMonth;

  /// The day with the most listens.
  final (DateTime, int) bestDay;
}

/// Enough listening to make a year worth looking back on.
const minimumListens = 100, minimumSongs = 20;

/// The year to look back on at [now]: from mid-December, and until the end of
/// January for those who were away. Null the rest of the time.
int? recapYear(DateTime now) {
  if (now.month == 12 && now.day >= 15) return now.year;
  if (now.month == 1) return now.year - 1;
  return null;
}

Iterable<Listen> _of(Iterable<Listen> all, int year) => all.where(
  (l) => DateTime.fromMillisecondsSinceEpoch(l.playedAt).year == year,
);

/// Whether [year] has enough listens, and enough different songs.
bool enoughFor(Iterable<Listen> all, int year) {
  final listens = _of(all, year).toList();
  return listens.length >= minimumListens &&
      listens.map((l) => l.path).toSet().length >= minimumSongs;
}

/// Null when there is not enough to say. [genreOf] gives the genre of a file.
Recap? recapOf(
  Iterable<Listen> all,
  int year,
  List<String> Function(String artist, String title) split,
  String Function(String path) genreOf,
) {
  if (!enoughFor(all, year)) return null;
  final listens = _of(all, year).toList();
  final months = <int, int>{};
  final days = <DateTime, int>{};
  for (final l in listens) {
    final t = DateTime.fromMillisecondsSinceEpoch(l.playedAt);
    months[t.month] = (months[t.month] ?? 0) + 1;
    final day = DateTime(t.year, t.month, t.day);
    days[day] = (days[day] ?? 0) + 1;
  }
  (K, int) most<K>(Map<K, int> counts) {
    var best = counts.entries.first;
    for (final e in counts.entries) {
      if (e.value > best.value) best = e;
    }
    return (best.key, best.value);
  }

  final artists = [for (final l in listens) ...split(l.artist, l.title)];
  return Recap(
    year: year,
    listens: listens.length,
    heard: Duration(
      milliseconds: listens.fold(0, (sum, l) => sum + l.durationMs),
    ),
    songs: top(listens.map((l) => '${l.title} · ${l.artist}'), 5),
    artists: top(artists, 5),
    genres: top(
      listens.map((l) => genreOf(l.path)).where((g) => g.isNotEmpty),
      3,
    ),
    distinctSongs: listens.map((l) => l.path).toSet().length,
    distinctArtists: artists.toSet().length,
    bestMonth: most(months),
    bestDay: most(days),
  );
}

String monthName(int month) => tr(
  const [
    'janvier',
    'février',
    'mars',
    'avril',
    'mai',
    'juin',
    'juillet',
    'août',
    'septembre',
    'octobre',
    'novembre',
    'décembre',
  ][month - 1],
);

/// Slides to swipe through, like the ones other music applications show.
class RecapPage extends StatefulWidget {
  const RecapPage(this.recap, {super.key});

  final Recap recap;

  @override
  State<RecapPage> createState() => _RecapPageState();
}

class _RecapPageState extends State<RecapPage> {
  final controller = PageController();
  int page = 0;
  final shot = GlobalKey();

  /// The slide on screen, as a picture to share.
  Future<void> _share() async {
    final boundary =
        shot.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return;
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) return;
    final folder = await getTemporaryDirectory();
    final file = File(
      p.join(folder.path, 'phalene-recap-${widget.recap.year}.png'),
    );
    await file.writeAsBytes(data.buffer.asUint8List());
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Widget _slide(
    Color background,
    Color text, {
    required String title,
    required String big,
    String? detail,
    List<String> lines = const [],
  }) => Container(
    color: background,
    padding: const EdgeInsets.all(32),
    child: DefaultTextStyle.merge(
      style: TextStyle(color: text),
      textAlign: TextAlign.center,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 24),
          Text(
            big,
            style: Theme.of(
              context,
            ).textTheme.displayMedium?.copyWith(color: text),
          ),
          if (detail != null) ...[
            const SizedBox(height: 12),
            Text(detail, style: Theme.of(context).textTheme.titleMedium),
          ],
          const SizedBox(height: 24),
          for (final (i, line) in lines.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                '${i + 1}. $line',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final r = widget.recap;
    final c = Theme.of(context).colorScheme;
    final hours = r.heard.inHours;
    final best = r.bestDay.$1;
    final slides = [
      _slide(
        c.primaryContainer,
        c.onPrimaryContainer,
        title: tr('Ton année {0}', [r.year]),
        big: tr('{0} h', [hours]),
        detail: tr('d’écoute, soit {0} écoutes', [r.listens]),
      ),
      _slide(
        c.secondaryContainer,
        c.onSecondaryContainer,
        title: tr('Tes titres de l’année'),
        big: '♪',
        lines: [for (final (name, n) in r.songs) '$name ($n)'],
      ),
      _slide(
        c.tertiaryContainer,
        c.onTertiaryContainer,
        title: tr('Tes artistes de l’année'),
        big: r.artists.first.$1,
        detail: tr('{0} écoutes', [r.artists.first.$2]),
        lines: [for (final (name, n) in r.artists.skip(1)) '$name ($n)'],
      ),
      if (r.genres.isNotEmpty)
        _slide(
          c.primaryContainer,
          c.onPrimaryContainer,
          title: tr('Ton genre favori'),
          big: r.genres.first.$1,
          lines: [for (final (name, n) in r.genres.skip(1)) '$name ($n)'],
        ),
      _slide(
        c.secondaryContainer,
        c.onSecondaryContainer,
        title: tr('Ton mois le plus musical'),
        big: monthName(r.bestMonth.$1),
        detail: tr('{0} écoutes', [r.bestMonth.$2]),
      ),
      _slide(
        c.tertiaryContainer,
        c.onTertiaryContainer,
        title: tr('Ta plus grosse journée'),
        big: '${best.day} ${monthName(best.month)}',
        detail: tr('{0} écoutes', [r.bestDay.$2]),
      ),
      _slide(
        c.primaryContainer,
        c.onPrimaryContainer,
        title: tr('Au total'),
        big: tr('{0} titres', [r.distinctSongs]),
        detail: tr('différents, de {0} artistes', [r.distinctArtists]),
      ),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Récap {0}', [r.year])),
        backgroundColor: Colors.transparent,
        actions: [
          IconButton(
            tooltip: tr('Partager cette image'),
            icon: const Icon(Icons.ios_share),
            onPressed: _share,
          ),
        ],
      ),
      extendBodyBehindAppBar: true,
      body: Stack(
        children: [
          RepaintBoundary(
            key: shot,
            child: PageView(
              controller: controller,
              onPageChanged: (i) => setState(() => page = i),
              children: slides,
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 24,
            child: SafeArea(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < slides.length; i++)
                    Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i == page
                            ? c.onSurface
                            : c.onSurface.withValues(alpha: 0.3),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens the recap of [year], or says why there is none.
Future<void> openRecap(
  NavigatorState navigator,
  ScaffoldMessengerState messenger,
  App app,
  int year,
) async {
  final listens = await app.annotations.listens();
  final genres = {
    for (final s in await app.library.watchSongs().first) s.path: s.genre,
  };
  final recap = recapOf(
    listens,
    year,
    app.artists.splitter(),
    (path) => genres[app.annotations.path(path)] ?? '',
  );
  if (recap == null) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Pas assez d’écoutes en {0} : il en faut au moins {1}, sur {2} titres différents.',
            [year, minimumListens, minimumSongs],
          ),
        ),
      ),
    );
    return;
  }
  navigator.push(MaterialPageRoute<void>(builder: (_) => RecapPage(recap)));
}

/// Offers the recap once, when the season comes, to those who have enough.
Future<void> offerRecap(BuildContext context, App app, DateTime now) async {
  final year = recapYear(now);
  if (year == null) return;
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  final key = 'recap_offered_$year';
  final preferences = await SharedPreferences.getInstance();
  if (preferences.getBool(key) ?? false) return;
  final listens = await app.annotations.listens();
  if (!enoughFor(listens, year)) return;
  await preferences.setBool(key, true);
  messenger.showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 15),
      content: Text(tr('Ton récap {0} est prêt !', [year])),
      action: SnackBarAction(
        label: tr('Voir'),
        onPressed: () => openRecap(navigator, messenger, app, year),
      ),
    ),
  );
}
