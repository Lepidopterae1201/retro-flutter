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

import 'package:flutter/material.dart';

import '../data/database.dart';
import '../data/grouping.dart';
import '../data/sorting.dart';
import '../cast/keep.dart';
import '../jam/ui.dart';
import '../podcasts/ui.dart';
import '../radio/ui.dart';
import '../spoken/ui.dart';
import '../tags/recap.dart';
import '../tags/statistics.dart';
import 'common.dart';
import 'navigation.dart';
import 'pages.dart';
import 'player.dart';
import 'playlists.dart';

/// The main screen: the chosen page, the mini player and the bottom bar.
class Shell extends StatefulWidget {
  const Shell(this.app, {super.key});

  final App app;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  /// Pages that can be ordered, with the ways to do it.
  static const _sortable = {
    Destination.songs: songKeys,
    Destination.albums: albumKeys,
    Destination.artists: artistKeys,
    Destination.folders: folderKeys,
    Destination.playlists: playlistKeys,
  };

  late final songs = widget.app.library.watchSongs();
  Destination? selected;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => widget.app.autoBackup.runIfDue(widget.app),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _fetchEpisodes());
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => offerRecap(context, widget.app, DateTime.now()),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// New episodes of the podcasts that download by themselves.
  Future<void> _fetchEpisodes() async {
    final came = await widget.app.podcasts.refresh();
    if (came > 0) await widget.app.library.rescan();
  }

  /// Files may have been added while away.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.app.library.rescan();
      widget.app.autoBackup.runIfDue(widget.app);
      _fetchEpisodes();
    }
    if (state == AppLifecycleState.paused) widget.app.handler.save();
  }

  Widget page(Destination destination, List<Song> kept, List<Song> every) {
    final app = widget.app;
    // Spoken files have their own page; folders still show them.
    final all = [
      for (final s in kept)
        if (!app.spoken.isSpoken(s.path)) s,
    ];
    final sorting = app.sorting;
    List<Group> groups(String page, List<SortKey> keys, List<Group> found) {
      final (key, up) = sorting.of(page, keys);
      return sortGroups(found, key, up);
    }

    return switch (destination) {
      Destination.songs => SongsPage(app, () {
        final (key, up) = sorting.of('songs', songKeys);
        return sortSongs(all, key, up);
      }()),
      Destination.albums => GroupsPage(
        app,
        groups('albums', albumKeys, albums(all)),
        icon: Icons.album,
        grid: true,
      ),
      Destination.artists => GroupsPage(
        app,
        groups('artists', artistKeys, artists(all, app.artists.of)),
        icon: Icons.person,
      ),
      Destination.statistics => StatisticsPage(app, every),
      Destination.folders => GroupsPage(
        app,
        groups('folders', folderKeys, folders(kept)),
        icon: Icons.folder,
      ),
      Destination.playlists => PlaylistsPage(app, every),
      Destination.search => SearchPage(app, all),
      Destination.radio => RadioPage(app),
      Destination.jam => JamPage(app, every),
      Destination.spoken => SpokenPage(app, [
        for (final s in kept)
          if (app.spoken.isSpoken(s.path)) s,
      ]),
      Destination.settings => SettingsPage(app),
    };
  }

  /// During a Jam, Back must not close the application.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.app.jam, widget.app.cast]),
    child: _content(),
    builder: (context, child) => PopScope(
      canPop:
          !Platform.isAndroid ||
          (widget.app.jam.session == null && widget.app.cast.device == null),
      onPopInvokedWithResult: (popped, _) {
        if (!popped) Awake.background();
      },
      child: child!,
    ),
  );

  Widget _content() {
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.app.navigation,
        widget.app.filters,
        widget.app.artists,
        widget.app.images,
        widget.app.spoken,
        widget.app.sorting,
        widget.app.liked,
      ]),
      builder: (context, _) {
        final visible = widget.app.navigation.visible;
        final current = visible.contains(selected) ? selected! : visible.first;
        return Scaffold(
          appBar: AppBar(
            title: Text(current.label),
            actions: [
              if (_sortable[current] case final keys?)
                SortButton(widget.app, current.name, keys),
              if (current == Destination.spoken)
                IconButton(
                  tooltip: tr('Podcasts'),
                  icon: const Icon(Icons.podcasts),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => PodcastsPage(widget.app),
                    ),
                  ),
                ),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(2),
              child: ValueListenableBuilder(
                valueListenable: widget.app.library.scanning,
                builder: (context, scanning, _) => scanning
                    ? const LinearProgressIndicator(minHeight: 2)
                    : const SizedBox(height: 2),
              ),
            ),
          ),
          body: SafeArea(
            top: false,
            bottom: false,
            child: StreamBuilder<List<Song>>(
              stream: songs,
              builder: (context, all) => all.hasData
                  ? KeyedSubtree(
                      key: ValueKey(current),
                      child: page(
                        current,
                        widget.app.filters.apply(all.data!),
                        all.data!,
                      ),
                    )
                  : const Center(child: CircularProgressIndicator()),
            ),
          ),
          bottomNavigationBar: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              MiniPlayer(widget.app),
              ScrollingBar(
                destinations: visible,
                selected: current,
                onSelected: (d) => setState(() => selected = d),
              ),
            ],
          ),
        );
      },
    );
  }
}
