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
import 'package:flutter/material.dart';

import '../ui/common.dart';
import '../ui/playlists.dart';
import 'feed.dart';
import 'podcasts.dart';

/// The podcasts followed, with a way to find and add others.
class PodcastsPage extends StatefulWidget {
  const PodcastsPage(this.app, {super.key});

  final App app;

  @override
  State<PodcastsPage> createState() => _PodcastsPageState();
}

class _PodcastsPageState extends State<PodcastsPage> {
  Podcasts get podcasts => widget.app.podcasts;

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _subscribe(String url) async {
    try {
      final feed = await podcasts.fetch(url);
      podcasts.subscribe(feed);
    } catch (e) {
      if (mounted) _say(tr('Flux illisible : {0}', [e]));
    }
  }

  Future<void> _add() async {
    final typed = await askName(
      context,
      tr('Ajouter un podcast'),
      '',
      tr('Adresse du flux ou mots à chercher'),
    );
    if (typed == null || !mounted) return;
    if (typed.startsWith('http')) return _subscribe(typed);
    try {
      final hits = await podcasts.search(typed);
      if (!mounted) return;
      if (hits.isEmpty) return _say(tr('Rien trouvé'));
      final chosen = await showModalBottomSheet<Hit>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (context) => ListView(
          shrinkWrap: true,
          children: [
            for (final h in hits)
              ListTile(
                title: Text(
                  h.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(h.artist),
                onTap: () => Navigator.pop(context, h),
              ),
          ],
        ),
      );
      if (chosen != null) await _subscribe(chosen.feed);
    } catch (e) {
      if (mounted) _say('$e');
    }
  }

  Future<void> _refresh() async {
    final came = await podcasts.refresh(force: true);
    if (came > 0) await widget.app.library.rescan();
    if (mounted) _say(tr('{0} nouvel(s) épisode(s)', [came]));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr('Podcasts')),
      actions: [
        IconButton(
          tooltip: tr('Chercher les nouveaux épisodes'),
          icon: const Icon(Icons.refresh),
          onPressed: _refresh,
        ),
      ],
    ),
    body: ListenableBuilder(
      listenable: podcasts,
      builder: (context, _) => ListView(
        children: [
          SwitchListTile(
            title: Text(tr('Télécharger seulement en Wi-Fi')),
            subtitle: Text(
              tr(
                'Les épisodes se téléchargent quand l’application est ouverte.',
              ),
            ),
            value: podcasts.wifiOnly,
            onChanged: podcasts.setWifiOnly,
          ),
          ListTile(
            leading: const Icon(Icons.add),
            title: Text(tr('Ajouter un podcast')),
            onTap: _add,
          ),
          for (final s in podcasts.all)
            ListTile(
              leading: const CircleAvatar(child: Icon(Icons.podcasts)),
              title: Text(
                s.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                s.auto == 0
                    ? tr('Téléchargement à la main')
                    : tr('Les {0} derniers épisodes, automatiquement', [
                        s.auto,
                      ]),
              ),
              trailing: IconButton(
                tooltip: tr('Se désabonner'),
                icon: const Icon(Icons.close),
                onPressed: () => podcasts.unsubscribe(s.url),
              ),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => FeedPage(widget.app, s.url),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

/// The episodes of one podcast.
class FeedPage extends StatefulWidget {
  const FeedPage(this.app, this.url, {super.key});

  final App app;
  final String url;

  @override
  State<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<FeedPage> {
  late final Future<Feed> feed = widget.app.podcasts.fetch(widget.url);

  Podcasts get podcasts => widget.app.podcasts;

  Future<void> _get(Feed f, Episode e) async {
    try {
      await podcasts.download(f.title, e);
      await widget.app.library.rescan();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('Téléchargement impossible : {0}', [error])),
          ),
        );
      }
    }
  }

  void _play(Feed f, Episode e) => widget.app.handler.playAll([
    MediaItem(
      id: podcasts.fileOf(f.title, e).path,
      title: e.title,
      artist: f.title,
    ),
  ]);

  Widget _episode(Feed f, Episode e) => ListenableBuilder(
    listenable: podcasts,
    builder: (context, _) {
      final bar = podcasts.progress[e.guid];
      final have = podcasts.has(f.title, e);
      final day = e.published == null
          ? ''
          : '${e.published!.day}/${e.published!.month}/${e.published!.year}';
      return ListTile(
        title: Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(day),
        trailing: bar != null
            ? ValueListenableBuilder<double?>(
                valueListenable: bar,
                builder: (context, done, _) => SizedBox.square(
                  dimension: 28,
                  child: CircularProgressIndicator(value: done, strokeWidth: 3),
                ),
              )
            : have
            ? IconButton(
                tooltip: tr('Supprimer le fichier'),
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  podcasts.delete(f.title, e);
                  await widget.app.library.rescan();
                },
              )
            : IconButton(
                tooltip: tr('Télécharger'),
                icon: const Icon(Icons.download),
                onPressed: () => _get(f, e),
              ),
        onTap: have ? () => _play(f, e) : null,
      );
    },
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<Feed>(
    future: feed,
    builder: (context, found) {
      final f = found.data;
      return Scaffold(
        appBar: AppBar(title: Text(f?.title ?? tr('Podcast'))),
        body: f == null
            ? Center(
                child: found.hasError
                    ? Text(tr('Flux illisible : {0}', [found.error]))
                    : const CircularProgressIndicator(),
              )
            : ListView(
                children: [
                  ListenableBuilder(
                    listenable: podcasts,
                    builder: (context, _) => ListTile(
                      title: Text(tr('Télécharger automatiquement')),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: SegmentedButton<int>(
                          segments: [
                            ButtonSegment(value: 0, label: Text(tr('Non'))),
                            for (final n in [1, 3, 5])
                              ButtonSegment(
                                value: n,
                                label: Text(
                                  n == 1
                                      ? tr('Le dernier')
                                      : tr('{0} derniers', [n]),
                                ),
                              ),
                          ],
                          selected: {podcasts.of(f.url)?.auto ?? 0},
                          onSelectionChanged: podcasts.of(f.url) == null
                              ? null
                              : (s) async {
                                  podcasts.setAuto(f, s.single);
                                  if (s.single > 0) {
                                    final came = await podcasts.refresh(
                                      force: true,
                                    );
                                    if (came > 0) {
                                      await widget.app.library.rescan();
                                    }
                                  }
                                },
                        ),
                      ),
                    ),
                  ),
                  if (podcasts.of(f.url) == null)
                    ListTile(
                      leading: const Icon(Icons.add),
                      title: Text(tr('S’abonner')),
                      onTap: () => setState(() => podcasts.subscribe(f)),
                    ),
                  for (final e in f.episodes.take(100)) _episode(f, e),
                ],
              ),
      );
    },
  );
}
