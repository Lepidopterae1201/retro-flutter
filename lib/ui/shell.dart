import 'dart:io';

import 'package:flutter/material.dart';

import '../data/database.dart';
import '../data/grouping.dart';
import '../cast/keep.dart';
import '../jam/ui.dart';
import '../radio/ui.dart';
import '../spoken/ui.dart';
import '../tags/statistics.dart';
import 'common.dart';
import 'navigation.dart';
import 'pages.dart';
import 'player.dart';
import 'playlists.dart';
import 'trials.dart';

/// The main screen: the chosen page, the mini player and the bottom bar.
class Shell extends StatefulWidget {
  const Shell(this.app, {super.key});

  final App app;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  late final songs = widget.app.library.watchSongs();
  Destination? selected;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Files may have been added while away.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) widget.app.library.rescan();
    if (state == AppLifecycleState.paused) widget.app.handler.save();
  }

  Widget page(Destination destination, List<Song> kept, List<Song> every) {
    final app = widget.app;
    // Spoken files have their own page; folders still show them.
    final all = [
      for (final s in kept)
        if (!app.spoken.isSpoken(s.path)) s,
    ];
    return switch (destination) {
      Destination.songs => SongsPage(app, all),
      Destination.albums => GroupsPage(
        app,
        albums(all),
        icon: Icons.album,
        grid: true,
      ),
      Destination.artists => GroupsPage(
        app,
        artists(all, app.artists.of),
        icon: Icons.person,
      ),
      Destination.statistics => StatisticsPage(app, every),
      Destination.folders => GroupsPage(app, folders(kept), icon: Icons.folder),
      Destination.playlists => PlaylistsPage(app, every),
      Destination.search => SearchPage(app, all),
      Destination.radio => RadioPage(app),
      Destination.jam => JamPage(app, every),
      Destination.spoken => SpokenPage(app, [
        for (final s in kept)
          if (app.spoken.isSpoken(s.path)) s,
      ]),
      Destination.settings => SettingsPage(app, trials: (_) => TrialsPage(app)),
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
      ]),
      builder: (context, _) {
        final visible = widget.app.navigation.visible;
        final current = visible.contains(selected) ? selected! : visible.first;
        return Scaffold(
          appBar: AppBar(
            title: Text(current.label),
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
